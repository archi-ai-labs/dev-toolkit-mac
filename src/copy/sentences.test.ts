import { describe, expect, it } from 'vitest';
import { LEADING_NAMES as DOMAIN_NAMES, lowerFirst as domainLowerFirst } from '../domain/text';
import type { Candidate, CandidateReason } from '../domain/types';
import {
  LEADING_NAMES,
  capitalizeFirst,
  cueLead,
  habitRowName,
  identityLine,
  lowerFirst,
  placePhrase,
  planSentence,
  reasonLine,
  voteLine,
} from './sentences';
import { vi } from './vi';

function candidate(reasons: CandidateReason[], extra: Partial<Candidate> = {}): Candidate {
  return {
    ref: { type: 'entry', id: 'e1' },
    label: 'Pha cà phê',
    kind: 'action',
    timeMin: 420,
    location: 'bàn ăn',
    schedule: { kind: 'daily' },
    score: 0,
    reasons,
    gap: [],
    ...extra,
  };
}

describe('case helpers', () => {
  it('lowerFirst keeps names that carry another capital', () => {
    expect(lowerFirst('Pha cà phê')).toBe('pha cà phê');
    expect(lowerFirst('Đánh răng')).toBe('đánh răng');
    expect(lowerFirst('YouTube trên sofa')).toBe('YouTube trên sofa');
    expect(lowerFirst('TV')).toBe('TV');
    expect(lowerFirst('')).toBe('');
  });

  it('lowerFirst keeps a known name typed with its capital', () => {
    expect(lowerFirst('Netflix 1 tập')).toBe('Netflix 1 tập');
    expect(lowerFirst('Facebook 10 phút')).toBe('Facebook 10 phút');
    expect(lowerFirst('Zalo cho mẹ')).toBe('Zalo cho mẹ');
    expect(lowerFirst('Google Meet với nhóm')).toBe('Google Meet với nhóm');
    expect(lowerFirst('Hà Nội')).toBe('Hà Nội');
    expect(lowerFirst('Zalopay')).toBe('zalopay');
    expect(lowerFirst('Hà hơi vào kính')).toBe('hà hơi vào kính');
    expect(lowerFirst('Lướt Facebook')).toBe('lướt Facebook');
  });

  it('lowerFirst matches the domain copy (copy cannot import it)', () => {
    expect([...LEADING_NAMES]).toEqual([...DOMAIN_NAMES]);
    const samples = [
      ...LEADING_NAMES.flatMap((n) => [n, `${n} 10 phút`, `${n}x`, n.toLowerCase()]),
      'Pha cà phê',
      'YouTube trên sofa',
      'TV',
      'Lướt Facebook',
      'Đánh răng',
      '',
    ];
    for (const s of samples) expect(lowerFirst(s), s).toBe(domainLowerFirst(s));
  });

  it('capitalizeFirst handles Vietnamese letters', () => {
    expect(capitalizeFirst('đọc sách')).toBe('Đọc sách');
    expect(capitalizeFirst('ăn tối')).toBe('Ăn tối');
    expect(capitalizeFirst('')).toBe('');
  });
});

describe('cueLead / planSentence', () => {
  it('uses "Sau khi" for actions and habits, "Khi" for events', () => {
    expect(cueLead('action', 'Pha cà phê')).toBe('Sau khi pha cà phê');
    expect(cueLead('habit', 'Mở sách, đọc 1 trang')).toBe('Sau khi mở sách, đọc 1 trang');
    expect(cueLead('event', 'Chuông báo thức reo')).toBe('Khi chuông báo thức reo');
  });

  it('builds the implementation intention', () => {
    expect(planSentence({ kind: 'action', anchorLabel: 'Pha cà phê', action: 'Mở sách, đọc 1 trang', location: 'bàn ăn' })).toBe(
      'Sau khi pha cà phê, tôi sẽ mở sách, đọc 1 trang ở bàn ăn.',
    );
    expect(
      planSentence({ kind: 'event', anchorLabel: 'Chuông báo thức reo', action: 'Mở sách, đọc 1 trang', location: 'phòng ngủ' }),
    ).toBe('Khi chuông báo thức reo, tôi sẽ mở sách, đọc 1 trang ở phòng ngủ.');
    expect(
      planSentence({ kind: 'habit', anchorLabel: 'Mở sách, đọc 1 trang', action: 'Viết 1 dòng vào sổ', location: 'bàn ăn' }),
    ).toBe('Sau khi mở sách, đọc 1 trang, tôi sẽ viết 1 dòng vào sổ ở bàn ăn.');
  });

  it('drops the place when there is none', () => {
    expect(planSentence({ kind: 'action', anchorLabel: 'Pha cà phê', action: 'Mở sách' })).toBe(
      'Sau khi pha cà phê, tôi sẽ mở sách.',
    );
    expect(planSentence({ kind: 'action', anchorLabel: 'Pha cà phê', action: 'Mở sách', location: '  ' })).toBe(
      'Sau khi pha cà phê, tôi sẽ mở sách.',
    );
  });

  it('never doubles punctuation the user typed', () => {
    expect(planSentence({ kind: 'action', anchorLabel: 'Pha cà phê.', action: 'Mở sách.', location: 'bàn ăn.' })).toBe(
      'Sau khi pha cà phê, tôi sẽ mở sách ở bàn ăn.',
    );
  });

  it('never says "ở ở" when the place already starts with "ở" or "tại"', () => {
    expect(planSentence({ kind: 'action', anchorLabel: 'Ăn tối', action: 'Rửa bát', location: 'ở nhà' })).toBe(
      'Sau khi ăn tối, tôi sẽ rửa bát ở nhà.',
    );
    expect(planSentence({ kind: 'action', anchorLabel: 'Ăn tối', action: 'Rửa bát', location: 'Ở bếp.' })).toBe(
      'Sau khi ăn tối, tôi sẽ rửa bát ở bếp.',
    );
    expect(planSentence({ kind: 'action', anchorLabel: 'Ăn tối', action: 'Rửa bát', location: 'tại bàn ăn' })).toBe(
      'Sau khi ăn tối, tôi sẽ rửa bát ở bàn ăn.',
    );
    expect(planSentence({ kind: 'action', anchorLabel: 'Ăn tối', action: 'Rửa bát', location: 'ở' })).toBe(
      'Sau khi ăn tối, tôi sẽ rửa bát.',
    );
  });

  it('keeps a name at the start of the action', () => {
    expect(planSentence({ kind: 'action', anchorLabel: 'Ăn tối', action: 'YouTube 5 phút', location: 'sofa' })).toBe(
      'Sau khi ăn tối, tôi sẽ YouTube 5 phút ở sofa.',
    );
  });
});

describe('placePhrase', () => {
  it('gives the place as it reads after "ở"', () => {
    expect(placePhrase('bàn ăn')).toBe('bàn ăn');
    expect(placePhrase(' ở nhà. ')).toBe('nhà');
    expect(placePhrase('Ở phòng khách')).toBe('phòng khách');
    expect(placePhrase('tại văn phòng')).toBe('văn phòng');
    expect(placePhrase('ở'.normalize('NFD') + ' nhà')).toBe('nhà');
    // Only the leading word: "ở" inside a place name stays.
    expect(placePhrase('chỗ ở mới')).toBe('chỗ ở mới');
    expect(placePhrase('ởnhà')).toBe('ởnhà');
    expect(placePhrase('')).toBe('');
    expect(placePhrase(undefined)).toBe('');
    expect(placePhrase('ở')).toBe('');
  });

  it('is applied wherever area copy writes "ở {place}", so "ở nhà" is never doubled', () => {
    expect(vi.today.placeLine('ở nhà')).toBe('ở nhà.');
    expect(vi.today.bundleLocked('tại bàn ăn', 'Netflix 1 tập')).toBe('ở bàn ăn. Sau đó được: Netflix 1 tập');
    expect(vi.wizard.sentenceNoAnchor('rửa bát', 'ở nhà')).toBe('Tôi sẽ rửa bát ở nhà.');
    expect(vi.wizard.sentenceNoAnchor('rửa bát', 'ở')).toBe('Tôi sẽ rửa bát.');
    expect(vi.wizard.anchor.locationDiffers('ở nhà', 'tại văn phòng')).toBe(
      'Thói quen ở nhà, còn việc gắn vào ở văn phòng. Cùng một chỗ thường dễ nhớ hơn.',
    );
    expect(vi.wizard.anchor.useAnchorLocation('ở văn phòng')).toBe('Đổi về văn phòng');
    expect(vi.habit.loop.cueText('sau khi ăn tối', 'ở nhà')).toBe('sau khi ăn tối, ở nhà');
    expect(vi.habit.loop.cuePlaceOnly('ở nhà')).toBe('ở nhà');
    expect(vi.habit.loop.locationDiffers('ở nhà', 'văn phòng')).toBe(
      'Thói quen ở nhà, còn việc gắn vào ở văn phòng. Cùng một chỗ thường dễ nhớ hơn.',
    );
    expect(vi.habit.loop.moveTo('ở văn phòng')).toBe('Đổi về văn phòng');
  });
});

describe('habitRowName', () => {
  it('names the row by its cue', () => {
    expect(habitRowName('action', 'Pha cà phê', 'Mở sách, đọc 1 trang')).toBe('Sau khi pha cà phê: Mở sách, đọc 1 trang');
    expect(habitRowName('event', 'Hết giờ làm', 'Giãn cơ')).toBe('Khi hết giờ làm: Giãn cơ');
  });
});

describe('identityLine', () => {
  it('joins statements with commas and "và"', () => {
    expect(identityLine([])).toBe('');
    expect(identityLine(['đọc sách'])).toBe('Tôi là người đọc sách.');
    expect(identityLine(['đọc sách', 'giữ sức khỏe'])).toBe('Tôi là người đọc sách và người giữ sức khỏe.');
    expect(identityLine(['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận'])).toBe(
      'Tôi là người đọc sách, người giữ sức khỏe và người viết code cẩn thận.',
    );
  });

  it('skips blank statements', () => {
    expect(identityLine(['  ', 'đọc sách'])).toBe('Tôi là người đọc sách.');
    expect(identityLine([''])).toBe('');
  });
});

describe('voteLine', () => {
  it('counts one vote for the person', () => {
    expect(voteLine('đọc sách')).toBe('+1 phiếu cho người đọc sách');
  });
});

describe('reasonLine', () => {
  it('joins the reasons that have copy, capitalised, ending with a full stop', () => {
    expect(reasonLine(candidate(['daily', 'sameLocation']))).toBe('Ngày nào cũng có, cùng chỗ: bàn ăn.');
    expect(reasonLine(candidate(['daily', 'ratedPlus']))).toBe('Ngày nào cũng có, đã là việc có giúp bạn.');
    expect(reasonLine(candidate(['daily', 'event']))).toBe('Ngày nào cũng có, tự xảy ra, không cần nhớ.');
    expect(reasonLine(candidate(['oftenRushed']))).toBe('Lúc này thường vội.');
  });

  it('uses a fixed order whatever the domain order', () => {
    expect(reasonLine(candidate(['ratedPlus', 'oftenRushed', 'event', 'sameLocation', 'daily']))).toBe(
      'Ngày nào cũng có, cùng chỗ: bàn ăn, tự xảy ra, không cần nhớ, lúc này thường vội, đã là việc có giúp bạn.',
    );
  });

  it('says nothing for ranking-only reasons', () => {
    expect(reasonLine(candidate([]))).toBe('');
    expect(reasonLine(candidate(['naturalPair', 'ratedMinus', 'vague', 'frequencyGap', 'notConsistent', 'sleep']))).toBe('');
  });

  it('skips the place reason when the candidate has no place', () => {
    expect(reasonLine(candidate(['sameLocation'], { location: undefined }))).toBe('');
    expect(reasonLine(candidate(['sameLocation'], { location: 'ở' }))).toBe('');
  });

  it('names the shared place without a typed "ở"', () => {
    expect(reasonLine(candidate(['sameLocation'], { location: 'ở bàn ăn' }))).toBe('Cùng chỗ: bàn ăn.');
  });
});
