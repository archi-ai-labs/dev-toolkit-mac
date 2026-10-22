import type { Candidate, CandidateReason } from '../domain/types';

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
  'Netflix', 'Facebook', 'Messenger', 'Instagram', 'Threads', 'Zalo', 'Telegram', 'Viber', 'Google',
  'Gmail', 'Outlook', 'Excel', 'Word', 'PowerPoint', 'Teams', 'Zoom', 'Slack', 'Notion', 'Discord',
  'Twitter', 'Reddit', 'Pinterest', 'Spotify', 'Duolingo', 'Kindle', 'Shopee', 'Lazada', 'Tiki', 'Grab',
  'Strava', 'Garmin', 'Apple', 'Samsung', 'Chrome', 'Coursera', 'Udemy', 'Starbucks', 'Highlands',
  'Phúc Long', 'Circle K',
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

/** Pieces are spliced into a sentence that adds its own punctuation. */
const clause = (s: string) => s.trim().replace(/[.!?…;,:]+$/u, '').trim();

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

/** "a", "a và b", "a, b và c". */
function joinVi(items: readonly string[]): string {
  if (items.length <= 1) return items.join('');
  return `${items.slice(0, -1).join(', ')} và ${items.slice(-1).join('')}`;
}

/** "+1 phiếu cho người đọc sách". */
export function voteLine(statement: string): string {
  return `+1 phiếu cho người ${clause(statement)}`;
}

/** SPEC §8.7 reason copy, in display order. Reasons without copy (pairing, penalties, buckets)
 *  only affect ranking. */
const REASON_ORDER: readonly CandidateReason[] = ['daily', 'sameLocation', 'event', 'oftenRushed', 'ratedPlus'];

function reasonText(reason: CandidateReason, c: Candidate): string | undefined {
  switch (reason) {
    case 'daily':
      return 'ngày nào cũng có';
    case 'sameLocation':
      return placePhrase(c.location) ? `cùng chỗ: ${placePhrase(c.location)}` : undefined;
    case 'event':
      return 'tự xảy ra, không cần nhớ';
    case 'oftenRushed':
      return 'lúc này thường vội';
    case 'ratedPlus':
      return 'đã là việc có giúp bạn';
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
