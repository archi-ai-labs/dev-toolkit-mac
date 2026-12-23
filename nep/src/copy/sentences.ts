import type { Candidate, CandidateReason } from '../domain/types';
import { formatMin } from './format';
// Cycles (vi/breakPlan and vi/habit import placePhrase from here) that are safe: neither side reads
// the other at module evaluation, only inside functions.
import { vi } from './vi';
import { breakPlan } from './vi/breakPlan';
import { review } from './vi/review';

// Sentence builders shared by the timeline, wizard, habit sheet and Bản thân.
// copy/ imports only types from domain (architecture §2), so the case helpers live here.

export type AnchorKind = 'action' | 'event' | 'habit';

/** Uppercase the first letter, keep the rest. */
export function capitalizeFirst(s: string): string {
  return s.charAt(0).toLocaleUpperCase('vi') + s.slice(1);
}

/** Names users often put first in a label, bundle or reward; they keep their capital in mid-sentence.
 *  The same list as domain/text.ts LEADING_NAMES (copy imports only types from domain); a test keeps
 *  the two lowerFirst copies equal. */
export const LEADING_NAMES: readonly string[] = [
  // apps and brands
  'Netflix', 'YouTube', 'TikTok', 'Facebook', 'Messenger', 'Instagram', 'Reels', 'Threads', 'Zalo',
  'Telegram', 'Viber', 'Google', 'Gmail', 'Outlook', 'Excel', 'Word', 'PowerPoint', 'Teams', 'Zoom',
  'Slack', 'Notion', 'Discord', 'Twitter', 'Reddit', 'Pinterest', 'Spotify', 'Duolingo', 'Kindle',
  'Shopee', 'Lazada', 'Tiki', 'Grab', 'Strava', 'Garmin', 'Apple', 'Samsung', 'Chrome', 'Coursera',
  'Udemy', 'Starbucks', 'Highlands', 'Phúc Long', 'Circle K',
  // places
  'Việt Nam', 'Hà Nội', 'Sài Gòn', 'Hồ Chí Minh', 'Đà Nẵng', 'Đà Lạt', 'Huế', 'Hải Phòng', 'Cần Thơ',
  'Nha Trang', 'Vũng Tàu', 'Hạ Long', 'Phú Quốc', 'Hồ Tây', 'Hồ Gươm',
];
const LEADING_NAME = new RegExp(
  `^(?:${[...LEADING_NAMES]
    .sort((a, b) => b.length - a.length)
    .map((n) => n.split(' ').join(String.raw`\s+`))
    .join('|')})${String.raw`(?![\p{L}\p{M}\p{N}])`}`,
  'iu',
);

/** Lowercase the first letter, unless the text starts with a name: a first word with another capital
 *  ("YouTube", "TV") or a known name typed with its capital ("Netflix 1 tập", "Hà Nội"). */
export function lowerFirst(s: string): string {
  const firstWord = s.split(/\s/u, 1)[0] ?? '';
  if (/\p{Lu}/u.test(firstWord.slice(1))) return s;
  if (/^\p{Lu}/u.test(s) && LEADING_NAME.test(s.normalize('NFC'))) return s;
  return s.charAt(0).toLocaleLowerCase('vi') + s.slice(1);
}

/** Pieces are spliced into a sentence that adds its own punctuation. The lookbehind lets a match start
 *  only where a run of marks starts: without it, a long run that does not end the text is retried from
 *  each of its marks, which is quadratic and froze Ngày on a crafted statement. */
export const clause = (s: string): string => s.trim().replace(/(?<![.!?…;,:])[.!?…;,:]+$/u, '').trim();

/** The place as it reads after "ở": trailing punctuation and a leading "ở"/"tại" the user typed are
 *  dropped, so "ở nhà." gives "nhà" and copy that writes "ở {place}" never says "ở ở nhà".
 *  '' for an empty or missing place. */
export function placePhrase(location: string | undefined): string {
  if (!location) return '';
  return clause(clause(location.normalize('NFC')).replace(/^(?:ở|tại)(?:\s+|$)/iu, ''));
}

/** "Sau khi pha cà phê" (action/habit) | "Khi chuông báo thức reo" (event). Label is lowerFirst'ed. */
export function cueLead(kind: AnchorKind, anchorLabel: string): string {
  const label = lowerFirst(clause(anchorLabel));
  return kind === 'event' ? `Khi ${label}` : `Sau khi ${label}`;
}

/** "Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn."
 *  "Khi chuông báo thức reo, tôi sẽ mở sách, đọc 1 trang ở phòng ngủ."
 *  Without location the " ở …" part is dropped. The place goes through placePhrase. */
export function planSentence(p: { kind: AnchorKind; anchorLabel: string; action: string; location?: string }): string {
  const place = placePhrase(p.location);
  const where = place ? ` ở ${place}` : '';
  return `${cueLead(p.kind, p.anchorLabel)}, tôi sẽ ${lowerFirst(clause(p.action))}${where}.`;
}

/** What a habit comes after, on Hôm nay: "Sau khi pha cà phê", "After: pha cà phê". */
export function afterLine(kind: AnchorKind, anchorLabel: string): string {
  return vi.home.after[kind === 'event' ? 'event' : 'action'](lowerFirst(clause(anchorLabel)));
}

/** Accessible name of a habit row: "Sau khi pha cà phê: Mở sách, đọc 1 trang". */
export function habitRowName(kind: AnchorKind, anchorLabel: string, action: string): string {
  return `${cueLead(kind, anchorLabel)}: ${clause(action)}`;
}

/** ["đọc sách"] -> "Tôi là người đọc sách."
 *  ["đọc sách", "giữ sức khỏe", "viết code cẩn thận"] ->
 *  "Tôi là người đọc sách, người giữ sức khỏe và người viết code cẩn thận."  [] -> "". */
export function identityLine(statements: readonly string[]): string {
  const people = statements.map(clause).filter(Boolean).map((s) => `người ${s}`);
  if (people.length === 0) return '';
  return `Tôi là ${joinVi(people)}.`;
}

/** identityLine in pieces: the fixed words, and each statement the user wrote (`own`), so the screen
 *  can tell the two apart by colour. Joined, the pieces read as identityLine; without `period`, as the
 *  line without its full stop ("Tôi là người đọc sách", a card title). [] -> []. */
export function identityParts(statements: readonly string[], period = true): { text: string; own: boolean }[] {
  const own = statements.map(clause).filter(Boolean);
  if (own.length === 0) return [];
  const parts = [{ text: 'Tôi là người ', own: false }];
  own.forEach((s, i) => {
    if (i > 0) parts.push({ text: i === own.length - 1 ? ' và người ' : ', người ', own: false });
    parts.push({ text: s, own: true });
  });
  if (period) parts.push({ text: '.', own: false });
  return parts;
}

/** identityParts without "Tôi là": "người đọc sách và người giữ sức khỏe", for a sentence that names
 *  the person mid-way (O4's question). [] -> []. */
export function peopleParts(statements: readonly string[]): { text: string; own: boolean }[] {
  return identityParts(statements, false).map((p, i) => (i === 0 ? { text: 'người ', own: false } : p));
}

/** "a", "a và b", "a, b và c". */
function joinVi(items: readonly string[]): string {
  if (items.length <= 1) return items.join('');
  return `${items.slice(0, -1).join(', ')} và ${items.slice(-1).join('')}`;
}

/** "+1 lần là người đọc sách": what a check-off adds, said for a moment on the row. */
export function voteLine(statement: string): string {
  return `+1 lần là người ${clause(statement)}`;
}

/** SPEC §8.7 reason copy, in display order. Reasons without copy (pairing, penalties, buckets)
 *  only affect ranking. */
const REASON_ORDER: readonly CandidateReason[] = ['daily', 'sameLocation', 'event', 'oftenRushed', 'ratedPlus'];

function reasonText(reason: CandidateReason, c: Candidate): string | undefined {
  switch (reason) {
    case 'daily':
      return 'ngày nào cũng có';
    case 'sameLocation':
      return placePhrase(c.location) ? `cùng ở ${placePhrase(c.location)} với thói quen này` : undefined;
    case 'event':
      return 'tự xảy ra, không cần nhớ';
    case 'oftenRushed':
      return 'lúc này thường vội';
    case 'ratedPlus':
      return 'bạn đã đánh giá là có giúp';
    default:
      return undefined;
  }
}

/** Reason line under an anchor candidate (SPEC §8.7 reason copy):
 *  "Ngày nào cũng có, cùng chỗ: bàn ăn." Empty string when there is nothing to say. */
export function reasonLine(c: Candidate): string {
  const present = new Set(c.reasons);
  const parts = REASON_ORDER.filter((r) => present.has(r))
    .map((r) => reasonText(r, c))
    .filter((t): t is string => Boolean(t));
  return parts.length ? `${capitalizeFirst(parts.join(', '))}.` : '';
}

/** The cue of a break plan: "Chuông báo thức reo, 06:30, ở phòng ngủ" (SPEC §13.7). Missing parts
 *  (no time, no place, an empty label) are left out. The label keeps its capital: the line follows
 *  "Ngay trước: " or "Tín hiệu: ". */
export function planCueLine(label: string, timeMin?: number, location?: string): string {
  const time = timeMin !== undefined && Number.isFinite(timeMin) ? formatMin(timeMin) : '';
  const place = location && placePhrase(location) ? breakPlan.cuePlace(location) : '';
  return [clause(label), time, place].filter(Boolean).join(', ');
}

/** "Tôi là người {text}." | "Tôi không phải người {text}." (vi.breakPlan.statementIAm / statementIAmNot).
 *  Trailing punctuation the user typed is dropped; '' for an empty text, which means no statement. */
export function statementLine(kind: 'iAm' | 'iAmNot', text: string): string {
  const t = clause(text);
  if (!t) return '';
  return kind === 'iAm' ? breakPlan.statementIAm(t) : breakPlan.statementIAmNot(t);
}

/** The toast and undo label after one more avoidance (vi.breakPlan.row.loggedFor / logged): names the
 *  plan's identity when there is one. The statement goes through clause, so an identity saved as
 *  "đọc sách." never gives "người đọc sách.. Tổng cộng". */
export function avoidLoggedLine(total: number, statement: string | undefined): string {
  const s = clause(statement ?? '');
  return s ? vi.breakPlan.row.loggedFor(total, s) : vi.breakPlan.row.logged(total);
}

/** "Lúc lỡ: vừa ăn tối xong; mệt sau giờ làm." (vi.breakPlan.slipNotes), the notes in the order given.
 *  Each note's own trailing punctuation is dropped; '' when no note has text. */
export function slipNotesLine(notes: readonly string[]): string {
  const list = notes.map(clause).filter(Boolean);
  return list.length > 0 ? breakPlan.slipNotes(list.join('; ')) : '';
}

/** The check-off toast that asks how the level felt (vi.habit.feel.toast, SPEC §14.4 T1). The copy
 *  puts its own full stop after the action, so one the user typed is dropped first. */
export function feelToastLine(action: string): string {
  return vi.habit.feel.toast(clause(action));
}

/** R1's name for an identity's strip of the week's strokes (vi.review.votesStripLabel). The statement
 *  sits mid-sentence, so its own trailing punctuation is dropped. */
export function weekStripLabel(total: number, added: number, statement: string): string {
  return review.votesStripLabel(total, added, clause(statement));
}

/** A feeling chip tapped in the slip dialog: it fills an empty note, or follows the note after ", "
 *  once the note's trailing punctuation is dropped. Lowercased either way: the note is spliced after
 *  "Lúc lỡ: " and "Tín hiệu lúc đó: ". */
export function noteWithChip(note: string, chip: string): string {
  const head = clause(note);
  const word = chip.toLocaleLowerCase('vi');
  return head ? `${head}, ${word}` : word;
}

/** The habit contract as text lines joined with "\n" (SPEC §13.7 contractText): heading, statement,
 *  start, the one-time changes (lowerFirst, joined with "; "), consequence, partner, then the
 *  signature line. A line whose value is missing or empty is left out. */
export function contractText(p: {
  statement?: { kind: 'iAm' | 'iAmNot'; text: string };
  dateLong: string;
  label: string;
  tasks: readonly string[];
  consequence?: string;
  partner?: string;
}): string {
  const c = breakPlan.contract;
  const tasks = p.tasks.map(clause).filter(Boolean).map(lowerFirst);
  const consequence = clause(p.consequence ?? '');
  const partner = clause(p.partner ?? '');
  return [
    c.heading,
    p.statement ? statementLine(p.statement.kind, p.statement.text) : '',
    c.from(p.dateLong.trim(), clause(p.label)),
    tasks.length > 0 ? c.how(tasks.join('; ')) : '',
    consequence ? c.consequence(consequence) : '',
    partner ? c.partner(partner) : '',
    partner ? `${c.sign}   ${c.signPartner(partner)}` : c.sign,
  ]
    .filter(Boolean)
    .join('\n');
}
