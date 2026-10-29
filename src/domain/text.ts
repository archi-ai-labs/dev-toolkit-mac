import type { Minute } from './types';

// Vietnamese text helpers and soft detectors. SPEC §8.4 (and architecture §7.6).
// Every detector matches on foldVi() output, so "buoi sang", "buổi sáng" and NFD input all match.
//
// Accent rule for short keywords. Folding makes many common words collide: đặt/đạt, dòng/đồng,
// tầng/tăng, kèm/kem, mưa/mua, ăn chay/chạy, kiểm/kiếm. For those keyword sets (see `keywords`),
// input that carries diacritics must match the keyword's own diacritics, and input typed entirely
// without diacritics is matched against the folded keyword. Multi-word phrases and units next to a
// number are distinctive enough to match on the folded text alone (see `loose`).

/** NFC, trim, collapse inner whitespace, lowercase. */
export function normalizeVi(s: string): string {
  return s.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase();
}

/** normalizeVi, then NFD, strip combining marks (\p{M}), đ -> d. "Thỏa" -> "thoa". */
export function foldVi(s: string): string {
  return normalizeVi(s).normalize('NFD').replace(/\p{M}/gu, '').replace(/đ/gu, 'd');
}

/** Same text after normalizeVi. Empty/undefined never equal. Locations compare with samePlace. */
export function sameText(a: string | undefined, b: string | undefined): boolean {
  if (a === undefined || b === undefined) return false;
  const na = normalizeVi(a);
  return na !== '' && na === normalizeVi(b);
}

// End-anchored trims start only where their run starts (the lookbehind). Without it a long run that
// does not end the text is retried from each of its characters, which is quadratic: a crafted backup
// froze Ngày that way.
const TRAILING_MARKS = /(?<![.!?…;,:])[.!?…;,:]+$/u;

/** The place a location names, for comparing two locations: normalizeVi, then trailing punctuation
 *  and a leading "ở"/"tại" the user typed are dropped ("Ở nhà." -> "nhà"). Copy splices locations the
 *  same way (copy/sentences.ts placePhrase). */
function placeKey(s: string): string {
  return normalizeVi(s)
    .replace(TRAILING_MARKS, '')
    .trim()
    .replace(/^(?:ở|tại)(?:\s+|$)/u, '');
}

/** Same place: "ở nhà" and "nhà" are one place, so neither the "cùng chỗ" score nor the
 *  "Thói quen ở …, còn việc gắn vào ở …" issue tells them apart. Empty/undefined never equal. */
export function samePlace(a: string | undefined, b: string | undefined): boolean {
  if (a === undefined || b === undefined) return false;
  const ka = placeKey(a);
  return ka !== '' && ka === placeKey(b);
}

/** Uppercase the first letter, keep the rest. A leading digit or quote is left as is ("2 phút …"). */
export function capitalizeFirst(s: string): string {
  return s.charAt(0).toUpperCase() + s.slice(1);
}

/** Lowercase the first letter, unless the text starts with a name: a first word with another capital
 *  ("YouTube 5 phút", "TV") or a known name typed with its capital ("Netflix 1 tập", "Hà Nội").
 *  "Pha cà phê" -> "pha cà phê". */
export function lowerFirst(s: string): string {
  const firstWord = /^\S+/u.exec(s)?.[0] ?? '';
  const tail = firstWord.slice(1);
  if (tail !== tail.toLowerCase()) return s;
  const head = s.charAt(0);
  if (head !== head.toLowerCase() && LEADING_NAME.test(normalizeVi(s))) return s;
  return head.toLowerCase() + s.slice(1);
}

// ---------- matching helpers ----------

const WORDCHAR = String.raw`\p{L}\p{N}`;
const START = `(?<![${WORDCHAR}])`;
const END = `(?![${WORDCHAR}])`;
const NUM = String.raw`\d+(?:[.,]\d+)?`;

interface ViText {
  norm: string;
  fold: string;
  /** Typed with diacritics (đ counts). */
  accented: boolean;
}

function viText(s: string): ViText {
  const norm = normalizeVi(s);
  const fold = foldVi(norm);
  return { norm, fold, accented: norm !== fold };
}

const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');

/** Alternation source for whole phrases; a space in a phrase matches any whitespace run. */
function alternation(phrases: readonly string[]): string {
  return [...phrases]
    .sort((a, b) => b.length - a.length)
    .map((p) => p.split(' ').map(escapeRe).join(String.raw`\s+`))
    .join('|');
}

/** Builds the pattern twice, once with accented and once with folded keywords, and picks one
 *  per input by the accent rule above. `build` receives the alternation of the keywords. */
function accentAware(phrases: readonly string[], build: (alt: string) => string): (t: ViText) => boolean {
  const exact = new RegExp(build(alternation(phrases.map(normalizeVi))), 'u');
  const folded = new RegExp(build(alternation(phrases.map(foldVi))), 'u');
  return (t) => (t.accented ? exact.test(t.norm) : folded.test(t.fold));
}

/** Whole-word keyword set under the accent rule. Phrases are written with their diacritics. */
function keywordSet(phrases: readonly string[]): (t: ViText) => boolean {
  return accentAware(phrases, (alt) => `${START}(?:${alt})${END}`);
}

/** Whole-word keyword predicate under the accent rule at the top of this file: input typed with
 *  diacritics must match a phrase's own diacritics ("Gõ phím" is not "phim"), input typed entirely
 *  without them matches the folded phrase ("nhau bia" is "nhậu"). Accents are judged on the whole
 *  input. With `at: 'start'` the phrase must open the text (leading punctuation aside), so a first-word
 *  test keeps the accent rule of the whole line. */
export function keywords(phrases: readonly string[], opts: { at?: 'anywhere' | 'start' } = {}): (text: string) => boolean {
  const test =
    opts.at === 'start'
      ? accentAware(phrases, (alt) => `^[^${WORDCHAR}]*(?:${alt})${END}`)
      : keywordSet(phrases);
  return (text) => test(viText(text));
}

/** Whole-word phrases matched on the folded text whatever the input's accents. */
function loose(phrases: readonly string[], flags = 'u'): RegExp {
  return new RegExp(`${START}(?:${alternation(phrases.map(foldVi))})${END}`, flags);
}

// ---------- leading names ----------

/** Names users often put first in a label, bundle or reward. They keep their capital in mid-sentence.
 *  Mirrored in copy/sentences.ts (copy may not import values from domain); a test keeps both equal. */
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
const LEADING_NAME = new RegExp(`^(?:${alternation(LEADING_NAMES.map(normalizeVi))})${END}`, 'iu');

// ---------- isVagueAnchor ----------

const VAGUE_PHRASES = [
  'buổi sáng',
  'buổi trưa',
  'buổi chiều',
  'buổi tối',
  'giờ nghỉ trưa',
  'giờ làm việc',
  'giờ làm',
  'sau giờ làm',
  'sau giờ làm việc',
  'khi rảnh',
  'lúc rảnh',
  'khi rảnh rỗi',
  'lúc rảnh rỗi',
  'lúc nào đó',
  'cuối ngày',
  'đầu ngày',
];
const VAGUE_TEST = loose(VAGUE_PHRASES);
const VAGUE_ALL = loose(VAGUE_PHRASES, 'gu');
// Words that can wrap a time span without naming an action ("vào buổi tối", "mỗi buổi sáng").
const VAGUE_FILLER = new Set(
  [
    'vào', 'trong', 'lúc', 'khi', 'tầm', 'khoảng', 'cả', 'mỗi', 'một', 'những', 'các', 'thời', 'gian',
    'của', 'tôi', 'mình', 'là', 'thường', 'sau', 'trước', 'sớm', 'muộn', 'hôm', 'nay', 'đó', 'nào', 'ngày',
  ].map(foldVi),
);

/** A time span rather than an action: buổi sáng/trưa/chiều/tối, giờ nghỉ trưa, giờ làm việc,
 *  sau giờ làm, khi/lúc rảnh, lúc nào đó, cuối ngày, đầu ngày. A label that names an action as well
 *  ("Chạy bộ buổi sáng", "Hết giờ làm") is not vague: only filler words and an "ở …" place may remain. */
export function isVagueAnchor(label: string): boolean {
  const fold = foldVi(label).replace(/[^\p{L}\p{N}\s]/gu, ' ');
  if (!VAGUE_TEST.test(fold)) return false;
  const rest = fold
    .replace(VAGUE_ALL, ' ')
    .replace(/(?:^|\s)o\s.*$/u, ' '); // "… ở văn phòng": the place is not an action
  return rest
    .split(/\s+/u)
    .filter(Boolean)
    .every((w) => VAGUE_FILLER.has(w));
}

// ---------- looksLikeOutcome ----------

const OUTCOME_UNIT = new RegExp(`${NUM}\\s*(?:(?:kg|km|trieu|tr)${END}|%)|\\$\\s*\\d|\\d\\s*\\$`, 'u');
const OUTCOME_MONEY_OR_WEIGHT = accentAware(['cân', 'đồng', 'đ'], (alt) => `${NUM}\\s*(?:${alt})${END}`);
const OUTCOME_DEADLINE = new RegExp(
  `${START}(?:truoc\\s+ngay|truoc\\s+tet|cuoi\\s+nam|cuoi\\s+thang|` +
    // "trong vòng 3 tháng" is a deadline, "trong vòng 2 phút" is a duration.
    `trong\\s+vong(?!\\s*${NUM}\\s*(?:phut|ph|p|giay)${END}))${END}`,
  'u',
);
const OUTCOME_VERB_NUMBER = accentAware(
  ['giảm', 'đạt', 'kiếm', 'tăng'],
  (alt) => `${START}(?:${alt})${END}(?:\\s+\\p{L}+){0,2}\\s*\\d`,
);
const OUTCOME_PHRASE = keywordSet(['giảm cân']);

/** Sounds like a result, not a repeatable action: digits with kg/cân/triệu/tr/đồng/đ/$/%/km;
 *  deadlines (trước ngày, trong vòng, cuối năm/tháng); giảm/đạt/kiếm/tăng followed by digits. Warns only. */
export function looksLikeOutcome(text: string): boolean {
  const t = viText(text);
  return (
    OUTCOME_UNIT.test(t.fold) ||
    OUTCOME_MONEY_OR_WEIGHT(t) ||
    OUTCOME_DEADLINE.test(t.fold) ||
    OUTCOME_VERB_NUMBER(t) ||
    OUTCOME_PHRASE(t)
  );
}

// ---------- exceedsTwoMinutes ----------

const MINUTES = new RegExp(`(?<![${WORDCHAR}.,])(${NUM})\\s*(?:phut|ph|p|')(?![${WORDCHAR}])`, 'gu');
const SECONDS = new RegExp(`(?<![${WORDCHAR}.,])(${NUM})\\s*giay${END}`, 'gu');
const LANGUAGES = '(?:anh|viet|nhat|trung|han|phap|duc|nga)';
const HOURS = new RegExp(
  // "lúc 6h" is a time, not a duration; "tiếng Anh" is a language.
  `(?<!luc\\s+)${START}(?:${NUM}|mot|hai|ba|nua)\\s*` +
    `(?:(?:gio|h)(?:\\s*\\d{1,2})?|tieng(?!\\s+${LANGUAGES}${END}))${END}`,
  'u',
);
const MINUTE_WORDS = new RegExp(`${START}(?:ba|bon|nam|sau|bay|tam|chin|muoi)(?:\\s+\\p{L}+)?\\s+phut${END}`, 'u');
const PAGES = new RegExp(`${START}(?:[2-9]|\\d{2,})\\s*trang${END}`, 'u');

const toNumber = (s: string) => Number(s.replace(',', '.'));

function anyAbove(re: RegExp, text: string, limit: number): boolean {
  for (const m of text.matchAll(re)) if (toNumber(m[1] ?? '0') > limit) return true;
  return false;
}

/** (\d+)\s*(phút|ph|p|') above 2, any giờ/tiếng/h duration, or more than 1 page (\b([2-9]|\d{2,})\s*trang\b).
 *  Also catches written-out minutes ("năm phút"), "nửa tiếng" and more than 120 giây. */
export function exceedsTwoMinutes(text: string): boolean {
  const f = foldVi(text);
  return (
    anyAbove(MINUTES, f, 2) ||
    anyAbove(SECONDS, f, 120) ||
    HOURS.test(f) ||
    MINUTE_WORDS.test(f) ||
    PAGES.test(f)
  );
}

// ---------- naturalPair ----------

// An anchor and a new habit that fit together: the anchor's moment invites the habit.
const NATURAL_PAIRS = [
  { anchor: ['cà phê', 'pha trà', 'uống trà'], behavior: ['đọc', 'viết', 'nhật ký', 'kế hoạch', 'thiền'] },
  { anchor: ['đánh răng'], behavior: ['chỉ nha khoa', 'súc miệng', 'rửa mặt', 'dưỡng da'] },
  {
    anchor: ['về nhà', 'về đến nhà', 'về tới nhà'],
    behavior: ['thay đồ', 'thay quần áo', 'tập thể dục', 'tập luyện', 'tập gym', 'tập yoga', 'yoga', 'giãn cơ', 'đi bộ'],
  },
  {
    anchor: ['thức dậy', 'tỉnh dậy', 'báo thức'],
    behavior: ['uống nước', 'cốc nước', 'dọn giường', 'giãn cơ', 'hít thở', 'thiền'],
  },
  { anchor: ['ăn sáng', 'ăn trưa', 'ăn tối'], behavior: ['vitamin', 'uống thuốc', 'rửa bát', 'đi bộ', 'dọn bàn'] },
  { anchor: ['lên giường', 'đi ngủ', 'sạc điện thoại'], behavior: ['đọc', 'nhật ký', 'biết ơn', 'thiền', 'hít thở'] },
  {
    anchor: ['mở laptop', 'mở máy', 'bật máy', 'ngồi vào bàn'],
    behavior: ['kế hoạch', 'việc quan trọng', 'danh sách', 'viết', 'code', 'lập trình'],
  },
  { anchor: ['gập laptop', 'tắt máy', 'hết giờ làm'], behavior: ['ghi lại', 'nhật ký', 'kế hoạch', 'dọn bàn'] },
  { anchor: ['tắm'], behavior: ['giãn cơ', 'dưỡng da', 'thiền'] },
  { anchor: ['rửa bát'], behavior: ['dọn', 'lau'] },
  { anchor: ['chạy xe', 'đi làm', 'ra khỏi nhà', 'lên xe'], behavior: ['nghe', 'podcast'] },
  { anchor: ['họp'], behavior: ['ghi chú', 'ghi lại'] },
].map((p) => ({ anchor: keywordSet(p.anchor), behavior: keywordSet(p.behavior) }));

/** Small keyword-pair table, e.g. cà phê ↔ đọc/viết, đánh răng ↔ dùng chỉ nha khoa, về nhà ↔ thay đồ/tập. */
export function naturalPair(anchorLabel: string, behavior: string): boolean {
  const a = viText(anchorLabel);
  const b = viText(behavior);
  return NATURAL_PAIRS.some((p) => p.anchor(a) && p.behavior(b));
}

// ---------- rewardMayConflict ----------

const SCREEN = ['điện thoại', 'lướt', 'mạng xã hội', 'facebook', 'tiktok', 'youtube', 'game'];
const REWARD_CONFLICTS = [
  {
    identity: [
      'sức khỏe', 'sức khoẻ', 'khỏe', 'khoẻ', 'lành mạnh', 'giảm cân', 'cân nặng', 'vóc dáng', 'vận động',
      'thể thao', 'thể dục', 'chạy bộ', 'tập gym', 'ăn uống', 'ăn sạch', 'eat clean',
    ],
    reward: [
      'trà sữa', 'bánh ngọt', 'đồ ngọt', 'bánh kẹo', 'kẹo', 'kem', 'nước ngọt', 'coca', 'pepsi', 'đồ chiên',
      'gà rán', 'khoai tây chiên', 'snack', 'bim bim', 'ăn vặt', 'pizza', 'fast food', 'mì tôm', 'socola',
      'sô cô la', 'chocolate', 'bia', 'rượu', 'thuốc lá',
    ],
  },
  { identity: ['ngủ', 'dậy sớm'], reward: [...SCREEN, 'cà phê', 'trà sữa', 'netflix', 'phim'] },
  { identity: ['tập trung', 'làm việc sâu'], reward: SCREEN },
  { identity: ['gia đình'], reward: SCREEN },
  {
    identity: ['tiết kiệm', 'chi tiêu', 'tài chính'],
    reward: ['mua sắm', 'mua', 'shopee', 'lazada', 'tiki', 'đặt đồ ăn', 'order', 'trà sữa'],
  },
  { identity: ['thuốc lá', 'hút thuốc'], reward: ['thuốc lá', 'hút thuốc', 'vape'] },
  { identity: ['rượu', 'bia', 'nhậu', 'tỉnh táo'], reward: ['rượu', 'bia', 'nhậu'] },
].map((c) => ({ identity: keywordSet(c.identity), reward: keywordSet(c.reward) }));

/** Soft hint: a reward that may work against the identity (e.g. "trà sữa" for "giữ sức khỏe"). */
export function rewardMayConflict(reward: string, statement: string): boolean {
  const r = viText(reward);
  const s = viText(statement);
  return REWARD_CONFLICTS.some((c) => c.identity(s) && c.reward(r));
}

// ---------- parseTimedLine ----------

const SEPARATORS = '[\\s,.;:\\-–—]';
const PERIODS: Record<string, (h: number) => number> = {
  sáng: (h) => h,
  trưa: (h) => (h >= 1 && h <= 2 ? h + 12 : h),
  chiều: (h) => (h >= 1 && h <= 11 ? h + 12 : h),
  tối: (h) => (h === 12 ? 0 : h >= 1 && h <= 11 ? h + 12 : h),
  đêm: (h) => (h === 12 ? 0 : h >= 7 && h <= 11 ? h + 12 : h),
};

type TimeToken = { kind: 'time'; min: Minute; end: number } | { kind: 'invalid' } | null;

/** Reads one time token at `i`: "6h45", "6h", "18g", "18g30", "6:45", "7 giờ", "7 giờ 15",
 *  "7 giờ rưỡi", "6 giờ kém 15" (05:45), optionally followed by sáng/trưa/chiều/tối/đêm. A bare
 *  hour only when `allowBare` (after "lúc"). A token followed by phút/tiếng/p is a duration: null. */
function readTime(s: string, i: number, allowBare: boolean): TimeToken {
  const sticky = (re: string) => new RegExp(re, 'iuy');
  const at = (re: string, pos: number) => {
    const r = sticky(re);
    r.lastIndex = pos;
    return r.exec(s);
  };

  const hourM = at('\\d{1,2}(?!\\d)', i);
  if (!hourM) return null;
  let pos = i + hourM[0].length;
  const hour = Number(hourM[0]);
  let minute = 0;
  let minutesRead = false;

  // "giờ" first: its g would otherwise read as the "18g" separator.
  const gio = at('\\s*(?:giờ|gio)(?![\\p{L}])', pos);
  const sep = gio ? null : at('[hg:]', pos);
  if (sep) {
    pos += 1;
    const mm = at('\\d{2}(?!\\d)', pos) ?? (sep[0] === ':' ? null : at('\\s*(?:rưỡi|ruoi)(?![\\p{L}])', pos));
    if (mm) {
      minute = /\d/u.test(mm[0]) ? Number(mm[0]) : 30;
      minutesRead = true;
      pos += mm[0].length;
    }
  } else if (gio) {
    pos += gio[0].length;
    const mm = at('\\s*(?:\\d{1,2}(?!\\d)|(?:rưỡi|ruoi)(?![\\p{L}]))', pos);
    if (mm) {
      const digits = /\d+/u.exec(mm[0]);
      minute = digits ? Number(digits[0]) : 30;
      minutesRead = true;
      pos += mm[0].length;
    }
  } else if (!allowBare) {
    return null;
  }

  // "6 giờ kém 15" (quarter to six) is 15 minutes before the hour. "kém" without minutes is not a
  // time we understand. By the accent rule above, "kem" (ice cream) stands for "kém" only in a line
  // typed without diacritics, and only when minutes follow.
  let early = 0;
  const kemM = minutesRead || sep?.[0] === ':' ? null : at('\\s+(kém|kem)(?![\\p{L}\\p{N}])', pos);
  const kem = kemM && ((kemM[1] ?? '').toLowerCase() === 'kém' || !viText(s).accented) ? kemM : null;
  if (kem) {
    const mm = at('\\s+(\\d{1,2})(?!\\d)(?:\\s*(?:phút|phut)(?![\\p{L}\\p{N}]))?', pos + kem[0].length);
    const n = Number(mm?.[1] ?? 0);
    if (mm && n >= 1 && n <= 59) {
      early = n;
      pos += kem[0].length + mm[0].length;
    } else if ((kem[1] ?? '').toLowerCase() === 'kém') {
      return null;
    }
  }

  let h = hour;
  const period = at('\\s+(sáng|trưa|chiều|tối|đêm)(?![\\p{L}])', pos);
  if (period) {
    const adjust = PERIODS[(period[1] ?? '').toLowerCase()];
    if (adjust && hour <= 12) h = adjust(hour);
    pos += period[0].length;
  }

  if (pos < s.length && !sticky(SEPARATORS).test(s.charAt(pos))) return null;
  if (at('\\s*(?:phút|phut|tiếng|tieng|p)(?![\\p{L}\\p{N}])', pos)) return null;
  if (hour > 23 || minute > 59) return { kind: 'invalid' };
  return { kind: 'time', min: (h * 60 + minute - early + 1440) % 1440, end: pos };
}

const tidyLabel = (s: string) => capitalizeFirst(s.replace(/\s+/gu, ' ').trim());

/** "6h45 đánh răng" -> { label: 'Đánh răng', timeMin: 405 }. See SPEC §8.4 for accepted forms.
 *  "đọc sách 20 phút" -> no time. "25h chạy" -> invalid token kept in the label.
 *  A line that is only a time keeps it as the label (an entry needs a name). */
export function parseTimedLine(input: string): { label: string; timeMin?: Minute } {
  const s = input.normalize('NFC').trim();
  const whole = { label: tidyLabel(s) };

  // Start of line, optionally "lúc …".
  const lead = /^(?:vào\s+)?(?:lúc|luc)\s+/iu.exec(s);
  const startAt = lead ? lead[0].length : 0;
  const head = readTime(s, startAt, lead !== null);
  if (head?.kind === 'time') {
    const label = s.slice(head.end).replace(new RegExp(`^${SEPARATORS}+`, 'u'), '');
    return label.trim() ? { label: tidyLabel(label), timeMin: head.min } : whole;
  }

  // End of line: "đánh răng 6:45", "họp lúc 9h15", "ăn sáng lúc 7".
  for (const m of s.matchAll(/(?<=^|\s)\d/gu)) {
    const p = m.index;
    const before = s.slice(0, p);
    const lucM = /(?:^|\s)((?:vào\s+)?(?:lúc|luc)\s+)$/iu.exec(before);
    const tail = readTime(s, p, lucM !== null);
    if (tail?.kind !== 'time' || !/^[\s.!]*$/u.test(s.slice(tail.end))) continue;
    const labelEnd = lucM ? p - (lucM[1] ?? '').length : p;
    // The lookbehind keeps this trim linear, as for TRAILING_MARKS.
    const label = s.slice(0, labelEnd).replace(new RegExp(`(?<!${SEPARATORS})${SEPARATORS}+$`, 'u'), '');
    return label.trim() ? { label: tidyLabel(label), timeMin: tail.min } : whole;
  }
  return whole;
}

/** Minutes after a bare hour or a spaced "h", read only as the answer to a time question (a timed line
 *  keeps them in its label): "6 30", "6.30", "6h 30" and "6 rưỡi" are 06:30. */
const CLOCK_MINUTES = /^(\d{1,2})(?:\s*[h.,:]\s*|\s+)(\d{2}|rưỡi|ruoi)(?![\p{L}\p{N}])/iu;
const PLAIN_PERIOD = /^\s+(sang|trua|chieu|toi|dem)$/iu;

/** The answer to "Mấy giờ bạn thức dậy?" or "Mấy giờ bạn đi ngủ?": a time at the start, a bare hour
 *  included ("6"), and whatever was typed after it ("6h35 tắt báo thức" -> rest "tắt báo thức").
 *  For bed time, 7 to 11 is the evening and 12 is midnight ("11" -> 23:00, "12" -> 00:00), unless
 *  the time names its part of the day ("11h sáng" -> 11:00). Null when no time leads the line, and
 *  when digits follow the time: those are more likely its minutes in a form not read here than a line. */
export function parseClock(input: string, role: 'wake' | 'sleep'): { timeMin: Minute; rest: string } | null {
  const s = input
    .normalize('NFC')
    .trim()
    .replace(CLOCK_MINUTES, (_m, h: string, mm: string) => (/\d/u.test(mm) ? `${h}h${mm}` : `${h}h ${mm}`));
  const head = readTime(s, 0, true);
  if (head?.kind !== 'time') return null;
  let timeMin = head.min;
  // By the accent rule, "11h dem" in a line typed without diacritics is 23:00. Only with nothing after
  // it: in "6h toi tat bao thuc", "toi" is "tôi".
  const plain = viText(s).accented ? undefined : PLAIN_PERIOD.exec(s.slice(head.end))?.[1]?.toLowerCase();
  const adjust = plain === undefined ? undefined : Object.entries(PERIODS).find(([p]) => foldVi(p) === plain)?.[1];
  const typedHour = Number(/^\d+/u.exec(s)?.[0]);
  if (adjust && typedHour <= 12) timeMin = (timeMin + (adjust(typedHour) - typedHour) * 60 + 1440) % 1440;
  const hour = Math.floor(timeMin / 60);
  const namesPart = plain !== undefined || /(?:sáng|trưa|chiều|tối|đêm)$/iu.test(s.slice(0, head.end));
  if (role === 'sleep' && !namesPart) {
    if (hour >= 7 && hour <= 11) timeMin += 12 * 60;
    else if (hour === 12) timeMin -= 12 * 60;
  }
  const end = plain === undefined ? head.end : s.length;
  const rest = s.slice(end).replace(new RegExp(`^${SEPARATORS}+`, 'u'), '').replace(/\s+/gu, ' ').trim();
  return /^\d/u.test(rest) ? null : { timeMin, rest };
}

// ---------- splitCompound ----------

const COMPOUND_ACCENTED = /\s+(?:và|rồi)\s+|\s*,\s*/giu;
const COMPOUND_PLAIN = /\s+(?:va|roi)\s+|\s*,\s*/giu;

/** A separator that does not split two actions: a decimal comma ("1,5 lít", "7,5km") or anything
 *  inside parentheses ("Ăn sáng (bánh mì, sữa)"). */
function joinsOneAction(s: string, m: RegExpExecArray): boolean {
  const at = m.index + m[0].indexOf(',');
  if (m[0].trim() === ',' && /\d/u.test(s.charAt(at - 1)) && /\d/u.test(s.charAt(at + 1))) return true;
  const before = s.slice(0, m.index);
  return (before.match(/\(/gu)?.length ?? 0) > (before.match(/\)/gu)?.length ?? 0);
}

/** Split on the first " và ", " rồi " or "," outside parentheses and not a decimal comma; both
 *  parts >= 2 chars; second part capitalized. Unaccented "va"/"roi" count only in a label typed
 *  entirely without diacritics. */
export function splitCompound(label: string): [string, string] | null {
  const s = label.normalize('NFC').trim();
  const re = viText(s).accented ? COMPOUND_ACCENTED : COMPOUND_PLAIN;
  const m = [...s.matchAll(re)].find((x) => !joinsOneAction(s, x));
  if (!m) return null;
  const first = s.slice(0, m.index).trim();
  const second = s.slice(m.index + m[0].length).trim();
  if ([...first].length < 2 || [...second].length < 2) return null;
  return [capitalizeFirst(first), capitalizeFirst(second)];
}

// ---------- suggestTwoMinute ----------

// Checked in this order; the first row with a matching verb wins.
const TWO_MINUTE = [
  { verbs: ['đọc'], suggestion: 'Mở sách, đọc 1 trang' },
  { verbs: ['chạy'], suggestion: 'Mang giày chạy, ra tới cửa' },
  { verbs: ['viết'], suggestion: 'Viết 1 câu' },
  { verbs: ['code', 'lập trình'], suggestion: 'Mở editor, viết 1 dòng' },
  { verbs: ['học tiếng anh'], suggestion: 'Mở app, học 1 từ' },
  { verbs: ['học'], suggestion: 'Mở tài liệu ra' },
  { verbs: ['thiền'], suggestion: 'Ngồi yên, hít thở 3 lần' },
  { verbs: ['tập', 'giãn cơ'], unless: ['tập trung'], suggestion: 'Trải thảm, làm 1 động tác' },
  { verbs: ['dọn'], suggestion: 'Dọn 1 món đồ' },
  { verbs: ['uống nước'], suggestion: 'Rót 1 cốc nước' },
].map((r) => ({ verbs: keywordSet(r.verbs), unless: r.unless ? keywordSet(r.unless) : undefined, suggestion: r.suggestion }));

/** Each phrase in its accented and its typed-without-diacritics spelling. */
const bothSpellings = (phrases: readonly string[]) => [...new Set(phrases.flatMap((p) => [normalizeVi(p), foldVi(p)]))];

const UNITS = bothSpellings([
  'phút', 'ph', 'p', 'giây', 'giờ', 'tiếng', 'h', 'lần', 'trang', 'km', 'm', 'lít', 'ml', 'cái', 'bài', 'chữ', 'từ',
  'câu', 'dòng', 'bước', 'vòng', 'hiệp', 'cốc', 'ly', 'quyển', 'cuốn', 'chương', 'động tác',
]);
const FREQUENCIES = bothSpellings(['mỗi ngày', 'hằng ngày', 'hàng ngày', 'mỗi sáng', 'mỗi tối', 'mỗi tuần']);
const AMOUNT = new RegExp(`${START}${NUM}\\s*(?:(?:${alternation(UNITS)})${END})?`, 'giu');
const FREQUENCY = new RegExp(`${START}(?:${alternation(FREQUENCIES)})${END}`, 'giu');

/** "Chuẩn bị để {behavior without amounts}", or undefined when nothing is left. */
function prepareFor(behavior: string): string | undefined {
  const core = behavior
    .normalize('NFC')
    .replace(AMOUNT, ' ')
    .replace(FREQUENCY, ' ')
    .replace(/\s+/gu, ' ')
    .trim()
    .replace(/(?<![\s,.;:\-–—])[\s,.;:\-–—]+$/u, ''); // linear, as for TRAILING_MARKS
  return core ? `Chuẩn bị để ${lowerFirst(core)}` : undefined;
}

/** Up to 2 two-minute versions: the first matching verb row in SPEC §8.4, then the
 *  "Chuẩn bị để …" fallback (the only suggestion when no verb matches). */
export function suggestTwoMinute(behavior: string): string[] {
  const t = viText(behavior);
  const row = TWO_MINUTE.find((r) => r.verbs(t) && !r.unless?.(t));
  const fallback = prepareFor(behavior);
  const out = [row?.suggestion, fallback].filter((s): s is string => s !== undefined);
  return [...new Set(out)].slice(0, 2);
}
