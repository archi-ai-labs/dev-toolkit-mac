import { describe, expect, it } from 'vitest';
import { looksRecurring } from '../domain/breakPlan';
import type { Candidate } from '../domain/types';
import {
  formatDateLong,
  formatDateShort,
  formatGap,
  formatSleep,
  relativeDays,
  scheduleLabel,
  weekdayList,
} from './format';
import {
  avoidLoggedLine,
  contractText,
  cueLead,
  habitRowName,
  identityLine,
  noteWithChip,
  planCueLine,
  planSentence,
  reasonLine,
  slipNotesLine,
  statementLine,
  voteLine,
} from './sentences';
import { vi } from './vi';

// SPEC §10 "Copy lint": every string in `vi`, every output of its interpolation functions, and the
// output of the shared format/sentence builders.

/** Letters with their combining marks count as one word, so "nhạt" never matches "hạt". */
const L = String.raw`[\p{L}\p{M}\p{N}]`;
const word = (w: string) => new RegExp(String.raw`(?<!${L})${w}(?!${L})`, 'iu');

const BANNED: readonly { label: string; re: RegExp }[] = [
  'chuỗi',
  'streak',
  'đừng bỏ cuộc',
  'thất bại',
  'làm hỏng',
  'ngày liên tiếp',
  '21 ngày',
  '66 ngày',
  'TODO',
  'đang phát triển',
  'sắp ra mắt',
  'coming soon',
  'lorem',
  'xuất bản',
  'hạt',
  'dòng ngày',
].map((w) => ({ label: w, re: word(w) }));

/** "Thoả", "Xoá", "khoẻ", "Huỷ": the spec spells these Thỏa, Xóa, khỏe, Hủy. The "u" of "qu" belongs
 *  to the consonant, so "quý" and "quỹ" are spelled right and are not flagged (SPEC §13.7). */
const OLD_TONE_PLACEMENT = /(o[áàảãạ]|o[éèẻẽẹ]|(?<!q)u[ýỳỷỹỵ])(?!\p{L})/iu;
const DAY_COUNTER = /\d+\s*ngày liền/iu;
const ALL_CAPS_WORD = new RegExp(String.raw`(?<!${L})\p{Lu}{3,}(?!${L})`, 'u');

/** Returns every rule a string breaks. `path` is the dotted key, e.g. "about.cards.cham.body". */
function lint(path: string, text: string): string[] {
  const s = text.normalize('NFC');
  const out: string[] = [];
  const fail = (rule: string) => out.push(`${path}: ${rule} in ${JSON.stringify(text)}`);
  if (s.trim() === '') fail('empty string');
  for (const { label, re } of BANNED) if (re.test(s)) fail(`banned "${label}"`);
  if (/^\s*hợp nhất\s*$/iu.test(s)) fail('banned heading "Hợp nhất"');
  if (s.includes('%') && !path.startsWith('about')) fail('"%" outside about');
  if (DAY_COUNTER.test(s)) fail('day counter');
  if (OLD_TONE_PLACEMENT.test(s)) fail('old tone placement (use Thỏa, Xóa, khỏe, Hủy)');
  if (s.includes(' · ')) fail('" · "');
  if (s.includes(' — ')) fail('" — "');
  if (ALL_CAPS_WORD.test(s)) fail('all-caps word');
  return out;
}

const SAMPLE_VALUES: readonly unknown[] = [0, 1, 3, 16, 'đọc sách', '07:00'];

/** Argument lists for an interpolation function: each sample repeated, plus alternating
 *  string/number lists for mixed signatures such as (label, n). */
function argumentLists(arity: number): unknown[][] {
  const n = Math.max(arity, 1);
  const lists: unknown[][] = SAMPLE_VALUES.map((v) => Array.from({ length: n }, () => v));
  lists.push(Array.from({ length: n }, (_, i) => (i % 2 === 0 ? 'đọc sách' : 3)));
  lists.push(Array.from({ length: n }, (_, i) => (i % 2 === 0 ? 3 : 'đọc sách')));
  lists.push(Array.from({ length: n }, (_, i) => (i % 2 === 0 ? '07:00' : 'đọc sách')));
  if (arity === 0) lists.push([]);
  return lists;
}

interface Walked {
  strings: { path: string; text: string }[];
  /** Functions that rendered nothing usable with any sample argument list. */
  unrenderable: string[];
}

function walk(value: unknown, path: string, acc: Walked, depth = 0): Walked {
  if (depth > 12) return acc;
  if (typeof value === 'string') {
    acc.strings.push({ path, text: value });
  } else if (typeof value === 'function') {
    let rendered = false;
    for (const args of argumentLists(value.length)) {
      let result: unknown;
      try {
        result = (value as (...a: unknown[]) => unknown)(...args);
      } catch {
        continue;
      }
      const before = acc.strings.length;
      walk(result, `${path}(${args.map((a) => JSON.stringify(a)).join(', ')})`, acc, depth + 1);
      if (acc.strings.length > before) rendered = true;
    }
    if (!rendered) acc.unrenderable.push(path);
  } else if (Array.isArray(value)) {
    value.forEach((v, i) => walk(v, `${path}[${i}]`, acc, depth + 1));
  } else if (value !== null && typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) walk(v, path ? `${path}.${k}` : k, acc, depth + 1);
  }
  return acc;
}

describe('copy lint (SPEC §10)', () => {
  const walked = walk(vi, '', { strings: [], unrenderable: [] });

  it('finds the copy', () => {
    expect(walked.strings.length).toBeGreaterThan(0);
  });

  it('every string and template output follows the copy rules', () => {
    const problems = walked.strings.flatMap(({ path, text }) => lint(path, text));
    expect(problems).toEqual([]);
  });

  it('every interpolation function renders with sample values', () => {
    expect(walked.unrenderable).toEqual([]);
  });

  it('shared format and sentence builders follow the copy rules', () => {
    const candidate: Candidate = {
      ref: { type: 'entry', id: 'e1' },
      label: 'Pha cà phê',
      kind: 'action',
      location: 'bàn ăn',
      schedule: { kind: 'daily' },
      score: 0,
      reasons: ['daily', 'sameLocation', 'event', 'oftenRushed', 'ratedPlus'],
      gap: [],
    };
    const outputs: Record<string, string> = {
      formatDateLong: formatDateLong('2026-10-22'),
      formatDateShort: formatDateShort('2026-10-21'),
      formatGap: formatGap(150),
      formatSleep: formatSleep(450),
      relativeDays: relativeDays(16),
      scheduleLabel: scheduleLabel({ kind: 'custom', days: [1, 3, 5] }),
      weekdayList: weekdayList([1, 3, 6, 0]),
      cueLead: cueLead('event', 'Chuông báo thức reo'),
      planSentence: planSentence({ kind: 'action', anchorLabel: 'Pha cà phê', action: 'Mở sách', location: 'bàn ăn' }),
      habitRowName: habitRowName('habit', 'Mở sách', 'Viết 1 dòng'),
      identityLine: identityLine(['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận']),
      voteLine: voteLine('đọc sách'),
      reasonLine: reasonLine(candidate),
      planCueLine: planCueLine('Chuông báo thức reo', 390, 'phòng ngủ'),
      'planCueLine(label)': planCueLine('Ăn tối'),
      'planCueLine(label, time)': planCueLine('Ăn tối', 1140),
      'planCueLine(label, place)': planCueLine('Ăn tối', undefined, 'ở bàn ăn'),
      'statementLine(iAm)': statementLine('iAm', 'để điện thoại ngoài phòng ngủ'),
      'statementLine(iAmNot)': statementLine('iAmNot', 'lướt điện thoại trên giường'),
      'avoidLoggedLine(statement)': avoidLoggedLine(3, 'đọc sách.'),
      avoidLoggedLine: avoidLoggedLine(1, undefined),
      slipNotesLine: slipNotesLine(['vừa ăn tối xong.', 'mệt sau giờ làm']),
      noteWithChip: noteWithChip('vừa tắt báo thức.', 'Căng thẳng'),
      contractText: contractText({
        statement: { kind: 'iAmNot', text: 'xem YouTube trên sofa' },
        dateLong: formatDateLong('2026-10-17'),
        label: 'Xem YouTube trên sofa',
        tasks: ['Tắt tự động phát tập tiếp theo', 'Đăng xuất tài khoản xem video trên TV'],
        consequence: 'rửa bát cả tuần',
        partner: 'Lan',
      }),
      'contractText(minimal)': contractText({
        dateLong: formatDateLong('2026-10-22'),
        label: 'Lướt điện thoại trên giường',
        tasks: ['Chuyển cục sạc ra khỏi phòng ngủ'],
      }),
      'contractText(iAm, partner only)': contractText({
        statement: { kind: 'iAm', text: 'để điện thoại ngoài phòng ngủ' },
        dateLong: formatDateLong('2026-10-22'),
        label: 'Lướt điện thoại trên giường',
        tasks: ['Chuyển cục sạc ra khỏi phòng ngủ'],
        partner: 'Lan',
      }),
    };
    const problems = Object.entries(outputs).flatMap(([path, text]) => lint(path, text));
    expect(problems).toEqual([]);
  });
});

describe('break plan copy (SPEC §13.7)', () => {
  const walked = walk(vi.breakPlan, 'breakPlan', { strings: [], unrenderable: [] });
  const rendered = (prefix: string) => walked.strings.some((s) => s.path.startsWith(prefix));

  it('walks every area of vi.breakPlan, functions included', () => {
    for (const area of Object.keys(vi.breakPlan)) expect(rendered(`breakPlan.${area}`), area).toBe(true);
    expect(rendered('breakPlan.contract.from(')).toBe(true);
    expect(rendered('breakPlan.row.pileName(')).toBe(true);
    expect(rendered('breakPlan.cuePlace(')).toBe(true);
  });

  it('follows the copy rules', () => {
    expect(walked.strings.flatMap(({ path, text }) => lint(path, text))).toEqual([]);
  });

  it('renders every interpolation from strings and numbers alone', () => {
    expect(walked.unrenderable).toEqual([]);
  });

  const byLever: Record<string, Record<string, readonly string[]>> = vi.breakPlan.suggest;
  const chips = Object.entries(byLever).flatMap(([lever, byTopic]) =>
    Object.entries(byTopic).flatMap(([topic, list]) => list.map((text) => ({ lever, topic, text }))),
  );

  it.each(chips)('$lever/$topic "$text" is a one-time change, not one to remember each time', ({ text }) => {
    expect(looksRecurring(text)).toBe(false);
  });

  it('suggests something for every topic under both levers, with no text offered twice', () => {
    const { hide, block } = vi.breakPlan.suggest;
    expect(Object.keys(block)).toEqual(Object.keys(hide));
    for (const topic of Object.keys(hide) as (keyof typeof hide)[]) {
      const both = [...hide[topic], ...block[topic]];
      expect(both.length, topic).toBeGreaterThan(0);
      expect(new Set(both.map((t) => t.toLocaleLowerCase('vi'))).size, topic).toBe(both.length);
    }
  });
});

describe('the lint itself', () => {
  it('catches each rule', () => {
    expect(lint('today.x', 'Giữ chuỗi 5 ngày')).toHaveLength(1);
    expect(lint('today.x', 'Thoả mãn')).toHaveLength(1);
    expect(lint('today.x', 'Xoá')).toHaveLength(1);
    expect(lint('today.x', 'Đã làm 30%')).toHaveLength(1);
    expect(lint('about.cham.body', 'Tốt hơn 1% mỗi ngày')).toEqual([]);
    expect(lint('today.x', '3 ngày liền')).toHaveLength(1);
    expect(lint('today.x', 'Mở · Đóng')).toHaveLength(1);
    expect(lint('today.x', 'Mở — Đóng')).toHaveLength(1);
    expect(lint('today.x', 'XONG rồi')).toHaveLength(1);
    expect(lint('today.x', 'Hợp nhất')).toHaveLength(1);
    expect(lint('today.x', '')).toHaveLength(1);
    expect(lint('today.x', 'Đếm hạt')).toHaveLength(1);
    expect(lint('today.x', 'Huỷ')).toHaveLength(1);
    expect(lint('today.x', 'Khoẻ')).toHaveLength(1);
  });

  it('matches whole words only, so ordinary Vietnamese passes', () => {
    expect(lint('today.x', 'Vị nhạt')).toEqual([]);
    expect(lint('today.x', 'Thỏa mãn, Xóa, khỏe, Hủy')).toEqual([]);
    expect(lint('today.x', 'Hợp nhất hai việc')).toEqual([]);
    expect(lint('today.x', 'Xem TV')).toEqual([]);
    expect(lint('today.x', '121 ngày')).toEqual([]);
  });

  it('does not flag the "u" of "qu" (quý, quỹ), which belongs to the consonant', () => {
    expect(lint('today.x', 'Quý một')).toEqual([]);
    expect(lint('today.x', 'Một khoản quỹ')).toEqual([]);
    expect(lint('today.x', 'Quỹ chung')).toEqual([]);
    // The old placement is still caught after any other consonant.
    expect(lint('today.x', 'Thuỷ')).toHaveLength(1);
  });
});
