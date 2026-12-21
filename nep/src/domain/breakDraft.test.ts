import { describe, expect, it } from 'vitest';
import { BREAK_STEPS, breakDraftHasContent, canCommitBreak, newBreakDraft, validateBreakStep } from './breakDraft';
import { NOW_ISO, hm, makeData, makeEntry, makeIdentity, sleep, wake } from './testFactories';
import type { BreakDraft } from './types';

const data = () =>
  makeData({
    entries: [
      wake({ label: 'Chuông báo thức reo' }),
      makeEntry({ id: 'e1', order: 2000, label: 'Lướt điện thoại trên giường', timeMin: hm(6, 32), rating: '-' }),
      sleep(),
    ],
    identities: [makeIdentity({ id: 'only', statement: 'giữ sức khỏe' })],
  });

const draft = (over: Partial<BreakDraft> = {}): BreakDraft => ({ ...newBreakDraft(data(), 'e1', NOW_ISO), ...over });

describe('newBreakDraft', () => {
  it('defaults: no identity even with one identity, iAmNot, the preceding entry, empty lists', () => {
    expect(newBreakDraft(data(), 'e1', NOW_ISO)).toEqual({
      entryId: 'e1',
      precedingEntryId: 'wake',
      feelings: [],
      hide: [],
      block: [],
      statementKind: 'iAmNot',
      startedAt: NOW_ISO,
    });
  });

  it('no precedingEntryId for the first entry', () => {
    const d = newBreakDraft(data(), 'wake', NOW_ISO);
    expect(d.precedingEntryId).toBeUndefined();
    expect('precedingEntryId' in d).toBe(false);
  });
});

describe('BREAK_STEPS', () => {
  it('cue, levers, review', () => {
    expect(BREAK_STEPS).toEqual(['cue', 'levers', 'review']);
  });
});

describe('validateBreakStep', () => {
  it('cue is always ok', () => {
    expect(validateBreakStep('cue', draft())).toEqual({ ok: true });
  });

  it('levers and review report missing task when only whitespace texts exist', () => {
    const blank = draft({ hide: ['  '], block: [''] });
    expect(validateBreakStep('levers', blank)).toEqual({ ok: false, missing: 'task' });
    expect(validateBreakStep('review', blank)).toEqual({ ok: false, missing: 'task' });
    expect(validateBreakStep('levers', draft())).toEqual({ ok: false, missing: 'task' });
  });

  it('one real task in either list is enough', () => {
    expect(validateBreakStep('levers', draft({ hide: ['Chuyển cục sạc ra khỏi phòng ngủ'] }))).toEqual({ ok: true });
    expect(validateBreakStep('review', draft({ block: ['', 'Hẹn giờ tắt wifi lúc 23:00'] }))).toEqual({ ok: true });
  });
});

describe('canCommitBreak', () => {
  it('needs at least one non-empty task text', () => {
    expect(canCommitBreak(draft())).toBe(false);
    expect(canCommitBreak(draft({ hide: [' '] }))).toBe(false);
    expect(canCommitBreak(draft({ block: ['Bật giới hạn thời gian cho app'] }))).toBe(true);
  });
});

describe('breakDraftHasContent', () => {
  it('false for a fresh draft, and for one-tap choices alone', () => {
    expect(breakDraftHasContent(draft())).toBe(false);
    expect(breakDraftHasContent(draft({ identityId: 'only', statementKind: 'iAm', precedingEntryId: undefined }))).toBe(false);
    expect(breakDraftHasContent(draft({ statementText: '  ', people: '', unattractive: {}, unsatisfying: { partner: ' ' } }))).toBe(false);
  });

  it.each<[string, Partial<BreakDraft>]>([
    ['a hide task', { hide: ['Gỡ app khỏi màn hình chính'] }],
    ['a block task', { block: ['Hẹn giờ tắt wifi lúc 23:00'] }],
    ['a feeling', { feelings: ['tired'] }],
    ['a need', { need: 'rest' }],
    ['a need note', { needNote: 'cho có việc trong tay' }],
    ['people', { people: 'một mình' }],
    ['statement text', { statementText: 'lướt điện thoại trên giường' }],
    ['a reframe', { unattractive: { reframe: 'Dậy nhẹ đầu' } }],
    ['a sentence to say', { unattractive: { pointAndCall: 'Mình sắp lướt' } }],
    ['a partner', { unsatisfying: { partner: 'Lan' } }],
    ['a consequence', { unsatisfying: { consequence: 'rửa bát cả tuần' } }],
  ])('true with %s', (_name, over) => {
    expect(breakDraftHasContent(draft(over))).toBe(true);
  });
});
