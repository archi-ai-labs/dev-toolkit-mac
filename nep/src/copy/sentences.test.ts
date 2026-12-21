import { describe, expect, it } from 'vitest';
import { LEADING_NAMES as DOMAIN_NAMES, lowerFirst as domainLowerFirst } from '../domain/text';
import type { Candidate, CandidateReason } from '../domain/types';
import { parseStatement } from '../features/break/guards';
import { clause as wizardClause } from '../features/wizard/helpers';
import {
  LEADING_NAMES,
  avoidLoggedLine,
  capitalizeFirst,
  contractText,
  cueLead,
  habitRowName,
  identityLine,
  identityParts,
  lowerFirst,
  noteWithChip,
  placePhrase,
  planCueLine,
  planSentence,
  reasonLine,
  slipNotesLine,
  statementLine,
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

  it('lowerFirst keeps the bad-habit brands planTopic keys on, however they are cased', () => {
    expect(lowerFirst('Youtube: tắt tự động phát')).toBe('Youtube: tắt tự động phát');
    expect(lowerFirst('Tiktok trước khi ngủ')).toBe('Tiktok trước khi ngủ');
    expect(lowerFirst('TikTok trước khi ngủ')).toBe('TikTok trước khi ngủ');
    expect(lowerFirst('Reels trên giường')).toBe('Reels trên giường');
    expect(lowerFirst('Xem Youtube trên sofa')).toBe('xem Youtube trên sofa');
  });

  it('lowerFirst matches the domain copy (copy cannot import it)', () => {
    expect([...LEADING_NAMES]).toEqual([...DOMAIN_NAMES]);
    const samples = [
      ...LEADING_NAMES.flatMap((n) => [n, `${n} 10 phút`, `${n}x`, n.toLowerCase()]),
      'Pha cà phê',
      'YouTube trên sofa',
      'TV',
      'Lướt Facebook',
      'Youtube: tắt tự động phát',
      'Tiktok trước khi ngủ',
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
      'Thói quen ở nhà, còn việc ngay trước ở văn phòng. Làm cùng một chỗ thường dễ nhớ hơn.',
    );
    expect(vi.wizard.anchor.useAnchorLocation('ở văn phòng')).toBe('Đổi về văn phòng');
    expect(vi.habit.loop.cueText('sau khi ăn tối', 'ở nhà')).toBe('sau khi ăn tối, ở nhà');
    expect(vi.habit.loop.cuePlaceOnly('ở nhà')).toBe('Ở nhà');
    expect(vi.habit.loop.locationDiffers('ở nhà', 'văn phòng')).toBe(
      'Thói quen ở nhà, còn việc ngay trước ở văn phòng. Làm cùng một chỗ thường dễ nhớ hơn.',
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

describe('identityParts', () => {
  const join = (parts: { text: string }[]) => parts.map((p) => p.text).join('');

  it('reads as identityLine, with only what the user wrote marked as their own', () => {
    for (const list of [[], ['đọc sách'], ['đọc sách', 'giữ sức khỏe'], ['đọc sách', 'giữ sức khỏe', 'viết code cẩn thận']]) {
      expect(join(identityParts(list))).toBe(identityLine(list));
    }
    const parts = identityParts(['đọc sách', 'giữ sức khỏe.']);
    expect(parts.filter((p) => p.own).map((p) => p.text)).toEqual(['đọc sách', 'giữ sức khỏe']);
    expect(parts.filter((p) => !p.own).map((p) => p.text)).toEqual(['Tôi là người ', ' và người ', '.']);
  });

  it('drops the full stop for a title', () => {
    expect(join(identityParts(['đọc sách'], false))).toBe('Tôi là người đọc sách');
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
  it('counts one more time as the person, without the word "phiếu"', () => {
    expect(voteLine('đọc sách')).toBe('+1 lần là người đọc sách');
  });
});

describe('reasonLine', () => {
  it('joins the reasons that have copy, capitalised, ending with a full stop', () => {
    expect(reasonLine(candidate(['daily', 'sameLocation']))).toBe('Ngày nào cũng có, cùng ở bàn ăn với thói quen này.');
    expect(reasonLine(candidate(['daily', 'ratedPlus']))).toBe('Ngày nào cũng có, bạn đã đánh giá là có giúp.');
    expect(reasonLine(candidate(['daily', 'event']))).toBe('Ngày nào cũng có, tự xảy ra, không cần nhớ.');
    expect(reasonLine(candidate(['oftenRushed']))).toBe('Lúc này thường vội.');
  });

  it('uses a fixed order whatever the domain order', () => {
    expect(reasonLine(candidate(['ratedPlus', 'oftenRushed', 'event', 'sameLocation', 'daily']))).toBe(
      'Ngày nào cũng có, cùng ở bàn ăn với thói quen này, tự xảy ra, không cần nhớ, lúc này thường vội, bạn đã đánh giá là có giúp.',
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
    expect(reasonLine(candidate(['sameLocation'], { location: 'ở bàn ăn' }))).toBe('Cùng ở bàn ăn với thói quen này.');
  });
});

describe('planCueLine', () => {
  it('writes label, time and place, as on the plan cue step', () => {
    expect(planCueLine('Chuông báo thức reo', 390, 'phòng ngủ')).toBe('Chuông báo thức reo, 06:30, ở phòng ngủ');
    expect(vi.breakPlan.cue.before(planCueLine('Chuông báo thức reo', 390, 'phòng ngủ'))).toBe(
      'Ngay trước: Chuông báo thức reo, 06:30, ở phòng ngủ',
    );
    expect(vi.breakPlan.sheet.cueRow(planCueLine('Ăn tối', 1140, 'bàn ăn'))).toBe('Ngay trước: Ăn tối, 19:00, ở bàn ăn');
  });

  it('leaves out the parts that are missing', () => {
    expect(planCueLine('Ăn tối', 1140)).toBe('Ăn tối, 19:00');
    expect(planCueLine('Ăn tối', undefined, 'bàn ăn')).toBe('Ăn tối, ở bàn ăn');
    expect(planCueLine('Ăn tối')).toBe('Ăn tối');
    expect(planCueLine('Ăn tối', undefined, '  ')).toBe('Ăn tối');
    expect(planCueLine('Ăn tối', undefined, 'ở')).toBe('Ăn tối');
    expect(planCueLine('', 1140, 'bàn ăn')).toBe('19:00, ở bàn ăn');
  });

  it('writes midnight as 00:00 and never doubles "ở" or punctuation', () => {
    expect(planCueLine('Về nhà', 0)).toBe('Về nhà, 00:00');
    expect(planCueLine('Về nhà.', 1110, 'ở nhà.')).toBe('Về nhà, 18:30, ở nhà');
    expect(planCueLine('Họp', 600, 'tại văn phòng')).toBe('Họp, 10:00, ở văn phòng');
  });

  it('keeps the label as typed, capital included', () => {
    expect(planCueLine('YouTube trên sofa', 1200)).toBe('YouTube trên sofa, 20:00');
  });
});

describe('statementLine', () => {
  it('builds each kind of sentence', () => {
    expect(statementLine('iAmNot', 'xem YouTube trên sofa')).toBe('Tôi không phải người xem YouTube trên sofa.');
    expect(statementLine('iAm', 'để điện thoại ngoài phòng ngủ')).toBe('Tôi là người để điện thoại ngoài phòng ngủ.');
  });

  it('never doubles the full stop, and says nothing for an empty text', () => {
    expect(statementLine('iAm', ' đọc sách. ')).toBe('Tôi là người đọc sách.');
    expect(statementLine('iAmNot', '   ')).toBe('');
  });
});

describe('contractText', () => {
  it('builds the card of SPEC §13.4 B4, line by line', () => {
    expect(
      contractText({
        statement: { kind: 'iAmNot', text: 'xem YouTube trên sofa' },
        dateLong: 'Thứ Bảy, 17 tháng 10',
        label: 'Xem YouTube trên sofa',
        tasks: ['Tắt tự động phát tập tiếp theo'],
        consequence: 'rửa bát cả tuần',
        partner: 'Lan',
      }).split('\n'),
    ).toEqual([
      'Thẻ cam kết',
      'Tôi không phải người xem YouTube trên sofa.',
      'Từ Thứ Bảy, 17 tháng 10, tôi bớt “Xem YouTube trên sofa”.',
      'Cách của tôi: tắt tự động phát tập tiếp theo.',
      'Nếu không giữ được, tôi sẽ rửa bát cả tuần.',
      'Người cùng giữ cam kết: Lan.',
      'Ký tên: ________   Lan ký: ________',
    ]);
  });

  it('joins several tasks with "; ", each lowercased unless it starts with a name', () => {
    const text = contractText({
      dateLong: 'Thứ Năm, 22 tháng 10',
      label: 'Lướt điện thoại trên giường',
      tasks: ['Chuyển cục sạc ra khỏi phòng ngủ', 'Facebook: đăng xuất, không lưu mật khẩu.', '  '],
    });
    expect(text.split('\n')[2]).toBe(
      'Cách của tôi: chuyển cục sạc ra khỏi phòng ngủ; Facebook: đăng xuất, không lưu mật khẩu.',
    );
  });

  it('leaves out every missing line; the signature stays', () => {
    expect(
      contractText({ dateLong: 'Thứ Năm, 22 tháng 10', label: 'Ăn vặt', tasks: ['Cất đồ ăn vặt lên ngăn tủ cao'] }),
    ).toBe(
      ['Thẻ cam kết', 'Từ Thứ Năm, 22 tháng 10, tôi bớt “Ăn vặt”.', 'Cách của tôi: cất đồ ăn vặt lên ngăn tủ cao.', 'Ký tên: ________'].join(
        '\n',
      ),
    );
    expect(
      contractText({
        statement: { kind: 'iAm', text: '' },
        dateLong: 'Thứ Năm, 22 tháng 10',
        label: 'Ăn vặt',
        tasks: [],
        consequence: ' ',
        partner: '',
      }),
    ).toBe(['Thẻ cam kết', 'Từ Thứ Năm, 22 tháng 10, tôi bớt “Ăn vặt”.', 'Ký tên: ________'].join('\n'));
  });

  it('shows the partner without a consequence, and the consequence without a partner', () => {
    const base = { dateLong: 'Thứ Năm, 22 tháng 10', label: 'Ăn vặt', tasks: ['Cất đồ ăn vặt lên ngăn tủ cao'] };
    const partnerOnly = contractText({ ...base, partner: 'Lan.' }).split('\n');
    expect(partnerOnly.slice(-2)).toEqual(['Người cùng giữ cam kết: Lan.', 'Ký tên: ________   Lan ký: ________']);
    const consequenceOnly = contractText({ ...base, consequence: 'rửa bát cả tuần.' }).split('\n');
    expect(consequenceOnly.slice(-2)).toEqual(['Nếu không giữ được, tôi sẽ rửa bát cả tuần.', 'Ký tên: ________']);
  });
});

describe('avoidLoggedLine', () => {
  it('names the identity when there is one, and gives the total', () => {
    expect(avoidLoggedLine(13, undefined)).toBe('Đã ghi thêm một lần tránh được. Tổng cộng 13 lần.');
    expect(avoidLoggedLine(13, 'giữ sức khỏe')).toBe(
      'Đã ghi thêm một lần tránh được, đúng như người giữ sức khỏe sẽ làm. Tổng cộng 13 lần.',
    );
  });

  it('drops the punctuation the statement was saved with, and a blank one names nobody', () => {
    expect(avoidLoggedLine(1, 'đọc sách.')).toBe('Đã ghi thêm một lần tránh được, đúng như người đọc sách sẽ làm. Tổng cộng 1 lần.');
    expect(avoidLoggedLine(1, ' . ')).toBe('Đã ghi thêm một lần tránh được. Tổng cộng 1 lần.');
  });
});

describe('slipNotesLine', () => {
  it('joins the notes with "; " in the order given, ending with one full stop', () => {
    expect(slipNotesLine(['vừa ăn tối xong', 'mệt sau giờ làm'])).toBe('Lúc lỡ làm: vừa ăn tối xong; mệt sau giờ làm.');
    expect(slipNotesLine(['vừa tắt báo thức'])).toBe(vi.breakPlan.slipNotes('vừa tắt báo thức'));
  });

  it('drops each note’s own punctuation, so the line never ends in ".." or reads ".;"', () => {
    expect(slipNotesLine(['vừa ăn tối xong.', ' mệt sau giờ làm… '])).toBe('Lúc lỡ làm: vừa ăn tối xong; mệt sau giờ làm.');
  });

  it('says nothing when no note has text', () => {
    expect(slipNotesLine([])).toBe('');
    expect(slipNotesLine(['', '  ', '.'])).toBe('');
  });
});

describe('noteWithChip', () => {
  it('fills an empty note with the chip, lowercased', () => {
    expect(noteWithChip('', 'Mệt')).toBe('mệt');
    expect(noteWithChip('  ', 'Căng thẳng')).toBe('căng thẳng');
  });

  it('follows a note after ", ", once its trailing punctuation is dropped', () => {
    expect(noteWithChip('vừa tắt báo thức', 'Mệt')).toBe('vừa tắt báo thức, mệt');
    expect(noteWithChip('vừa ăn tối xong. ', 'Chán')).toBe('vừa ăn tối xong, chán');
    expect(noteWithChip('mệt,', 'Chán')).toBe('mệt, chán');
  });
});

describe('trailing marks', () => {
  // The trim before the lookbehind, kept only as the reference: same output, but a long run of marks
  // that does not end the text made it quadratic.
  const oldClause = (s: string) => s.trim().replace(/[.!?…;,:]+$/u, '').trim();

  /** Fixed cases plus short strings over letters, spaces and marks, from a seeded LCG. */
  function samples(): string[] {
    let x = 7;
    const r = () => {
      x = (x * 1664525 + 1013904223) >>> 0;
      return x / 2 ** 32;
    };
    const alphabet = ['a', 'đ', ' ', '.', ',', '!', '?', '…', ';', ':', '-'];
    const random = Array.from({ length: 400 }, () =>
      Array.from({ length: Math.floor(r() * 12) }, () => alphabet[Math.floor(r() * alphabet.length)]).join(''),
    );
    return ['Pha cà phê...', '...', 'a.b.', 'a!?', '…', 'x', '', ' đọc sách .  ', 'Hà Nội; ', 'a.,;:!?…', 'a . . .', ...random];
  }

  it('drops the same marks as before, here and in the wizard and plan copies', () => {
    for (const s of samples()) {
      expect(voteLine(s)).toBe(`+1 lần là người ${oldClause(s)}`);
      expect(wizardClause(s)).toBe(oldClause(s));
      expect(parseStatement(s).text).toBe(oldClause(s.normalize('NFC')));
    }
  });

  it('stays linear on a long run of marks inside the text', () => {
    const long = `a${'.'.repeat(200_000)}b`;
    const runs: [string, () => unknown][] = [
      ['identityParts', () => identityParts([long])],
      ['placePhrase', () => placePhrase(long)],
      ['habitRowName', () => habitRowName('action', long, long)],
      ['wizard clause', () => wizardClause(long)],
      ['parseStatement', () => parseStatement(long)],
    ];
    for (const [name, run] of runs) {
      const started = performance.now();
      run();
      expect(performance.now() - started, name).toBeLessThan(500);
    }
    expect(placePhrase(long)).toBe(long);
  });
});
