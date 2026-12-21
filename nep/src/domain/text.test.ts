import { describe, expect, it } from 'vitest';
import {
  capitalizeFirst,
  exceedsTwoMinutes,
  foldVi,
  isVagueAnchor,
  keywords,
  looksLikeOutcome,
  lowerFirst,
  naturalPair,
  normalizeVi,
  parseClock,
  parseTimedLine,
  rewardMayConflict,
  samePlace,
  sameText,
  splitCompound,
  suggestTwoMinute,
} from './text';

const nfd = (s: string) => s.normalize('NFD');
/** The three spellings every detector must accept: accented, folded (typed without diacritics), NFD. */
const spellings = (s: string) => [s, foldVi(s), nfd(s)];

describe('normalizeVi / foldVi', () => {
  it('NFC, trims, collapses whitespace and lowercases', () => {
    expect(normalizeVi('  Pha   CÀ\tphê ')).toBe('pha cà phê');
    expect(normalizeVi(nfd('Thỏa mãn'))).toBe('thỏa mãn'.normalize('NFC'));
  });

  it('strips marks and maps đ to d', () => {
    expect(foldVi('Thỏa mãn')).toBe('thoa man');
    expect(foldVi('Đánh răng')).toBe('danh rang');
    expect(foldVi(nfd('Buổi sáng'))).toBe('buoi sang');
  });

  it('sameText compares normalized text; empty never equal', () => {
    expect(sameText('Bàn ăn ', 'bàn  ăn')).toBe(true);
    expect(sameText(nfd('bàn ăn'), 'bàn ăn')).toBe(true);
    expect(sameText('bàn ăn', 'ban an')).toBe(false);
    expect(sameText('', '')).toBe(false);
    expect(sameText(undefined, undefined)).toBe(false);
    expect(sameText('  ', ' ')).toBe(false);
  });

  it('samePlace treats a typed "ở"/"tại" and trailing punctuation as the same place', () => {
    expect(samePlace('ở nhà', 'nhà')).toBe(true);
    expect(samePlace('Tại bàn ăn.', 'bàn  ăn')).toBe(true);
    expect(samePlace(nfd('Ở nhà'), 'nhà')).toBe(true);
    expect(samePlace('ở nhà', 'ở cửa nhà')).toBe(false);
    // Only a whole leading word: "ởnhà" or "tạibàn" are not stripped.
    expect(samePlace('tạibàn', 'bàn')).toBe(false);
    expect(samePlace('ở', '')).toBe(false);
    expect(samePlace(undefined, 'nhà')).toBe(false);
  });
});

describe('capitalizeFirst / lowerFirst', () => {
  it('capitalizes the first character only', () => {
    expect(capitalizeFirst('đánh răng')).toBe('Đánh răng');
    expect(capitalizeFirst('2 phút đọc')).toBe('2 phút đọc');
    expect(capitalizeFirst('')).toBe('');
  });

  it('lowercases the first letter unless the first word carries another capital', () => {
    expect(lowerFirst('Pha cà phê')).toBe('pha cà phê');
    expect(lowerFirst('Ăn sáng')).toBe('ăn sáng');
    expect(lowerFirst('YouTube 5 phút')).toBe('YouTube 5 phút');
    expect(lowerFirst('TV')).toBe('TV');
    expect(lowerFirst('Xem YouTube trên sofa')).toBe('xem YouTube trên sofa');
    expect(lowerFirst('')).toBe('');
  });

  it('keeps a known name typed with its capital at the start', () => {
    expect(lowerFirst('Netflix 1 tập')).toBe('Netflix 1 tập');
    expect(lowerFirst('Facebook 10 phút')).toBe('Facebook 10 phút');
    expect(lowerFirst('Zalo cho mẹ')).toBe('Zalo cho mẹ');
    expect(lowerFirst('Google Meet với nhóm')).toBe('Google Meet với nhóm');
    expect(lowerFirst('Hà Nội')).toBe('Hà Nội');
    expect(lowerFirst(nfd('Hà Nội mùa thu'))).toBe(nfd('Hà Nội mùa thu'));
    expect(lowerFirst('Phúc Long gần nhà')).toBe('Phúc Long gần nhà');
    // Only the whole word counts, and a verb before a name is still lowercased.
    expect(lowerFirst('Zalopay')).toBe('zalopay');
    expect(lowerFirst('Hà hơi vào kính')).toBe('hà hơi vào kính');
    expect(lowerFirst('Lướt Facebook')).toBe('lướt Facebook');
  });

  it('keeps YouTube, TikTok and Reels typed with one capital, as Vietnamese users often write them', () => {
    expect(lowerFirst('Youtube: tắt tự động phát')).toBe('Youtube: tắt tự động phát');
    expect(lowerFirst('Tiktok trước khi ngủ')).toBe('Tiktok trước khi ngủ');
    expect(lowerFirst('Reels trên giường')).toBe('Reels trên giường');
  });
});

describe('isVagueAnchor', () => {
  const vague = [
    'Buổi sáng',
    'Buổi trưa',
    'buổi chiều',
    'Vào buổi tối',
    'Giờ nghỉ trưa',
    'Giờ làm việc',
    'Trong giờ làm việc',
    'Sau giờ làm',
    'Khi rảnh',
    'Lúc rảnh rỗi',
    'Lúc nào đó',
    'Cuối ngày',
    'Đầu ngày',
    'Mỗi buổi sáng',
    'Giờ nghỉ trưa ở văn phòng',
  ];
  it.each(vague)('flags "%s" in every spelling', (label) => {
    for (const s of spellings(label)) expect(isVagueAnchor(s)).toBe(true);
  });

  const concrete = ['Pha cà phê', 'Ăn sáng', 'Hết giờ làm', 'Chạy bộ buổi sáng', 'Lướt mạng xã hội sau bữa trưa', 'Ăn tối'];
  it.each(concrete)('does not flag the action "%s"', (label) => {
    for (const s of spellings(label)) expect(isVagueAnchor(s)).toBe(false);
  });
});

describe('looksLikeOutcome', () => {
  const outcomes = [
    'giảm 5 kg trước Tết',
    'Giảm 5kg',
    'tiết kiệm 10 triệu',
    'kiếm 5tr mỗi tháng',
    'có 100 đồng',
    'trả nợ 500đ',
    'giảm 3 cân',
    'tăng 10% doanh số',
    'kiếm $100',
    'chạy được 10 km',
    'xong trước ngày 30/4',
    'học xong trong vòng 3 tháng',
    'đọc 12 cuốn sách cuối năm',
    'đạt 1000 người theo dõi',
    'tăng lên 60 kg',
    'giảm cân',
  ];
  it.each(outcomes)('flags "%s" in every spelling', (text) => {
    for (const s of spellings(text)) expect(looksLikeOutcome(s)).toBe(true);
  });

  const actions = [
    'đọc sách',
    'Chạy bộ 15 phút',
    'giữ sức khỏe',
    'Đặt 2 cuốn sách lên bàn',
    'Viết 3 dòng code',
    'Thiền trong vòng 2 phút',
    'Leo cầu thang lên tầng 5',
    'Kiểm tra 3 email',
    'Đọc sách 20 phút',
    'viết code cẩn thận',
  ];
  it.each(actions)('does not flag the action "%s"', (text) => {
    expect(looksLikeOutcome(text)).toBe(false);
    expect(looksLikeOutcome(nfd(text))).toBe(false);
  });
});

describe('exceedsTwoMinutes', () => {
  const long = [
    'Đọc sách 20 phút',
    'Chạy bộ 5 phút',
    "Thiền 10'",
    'Tập 15p',
    'Học 3ph',
    'Đọc 1 tiếng',
    'Chạy 1h',
    'Học 1h30',
    'Đi bộ 2 giờ',
    'Đọc nửa tiếng',
    'Đọc 2 trang',
    'Đọc 10 trang',
    'Viết năm phút',
    'Thở 150 giây',
  ];
  it.each(long)('flags "%s" in every spelling', (text) => {
    for (const s of spellings(text)) expect(exceedsTwoMinutes(s)).toBe(true);
  });

  const short = [
    'Mở sách, đọc 1 trang',
    'Thiền 2 phút',
    'Hít thở 1,5 phút',
    'Viết 1 dòng vào sổ',
    'Học tiếng Anh 1 từ',
    'Mở sách lúc 6h',
    'Trải thảm, giãn cơ 1 động tác',
    'Thở 30 giây',
  ];
  it.each(short)('does not flag "%s"', (text) => {
    for (const s of spellings(text)) expect(exceedsTwoMinutes(s)).toBe(false);
  });
});

describe('naturalPair', () => {
  it.each([
    ['Pha cà phê', 'Đọc sách 20 phút'],
    ['Pha cà phê', 'Viết nhật ký'],
    ['Đánh răng', 'Dùng chỉ nha khoa'],
    ['Về đến nhà', 'Thay đồ tập'],
    ['Về đến nhà', 'Giãn cơ 10 phút'],
    ['Lên giường', 'Đọc sách'],
    ['Mở laptop', 'Viết kế hoạch trong ngày'],
    ['Chạy xe đi làm', 'Nghe podcast'],
  ])('pairs "%s" with "%s" in every spelling', (anchor, behavior) => {
    for (const a of spellings(anchor)) for (const b of spellings(behavior)) expect(naturalPair(a, b)).toBe(true);
  });

  it.each([
    ['Đánh răng', 'Đọc sách 20 phút'],
    ['Về đến nhà', 'Tập trung làm việc'],
    ['Pha cà phê', 'Chạy bộ'],
    ['Tâm sự với vợ', 'Giãn cơ'],
  ])('does not pair "%s" with "%s"', (anchor, behavior) => {
    expect(naturalPair(anchor, behavior)).toBe(false);
  });
});

describe('rewardMayConflict', () => {
  it.each([
    ['Uống trà sữa', 'giữ sức khỏe'],
    ['một cái kem', 'ăn uống lành mạnh'],
    ['Lướt TikTok 10 phút', 'ngủ đủ giấc'],
    ['Lướt điện thoại', 'có mặt cho gia đình'],
    ['Mua một món đồ trên Shopee', 'tiết kiệm'],
    ['Một lon bia', 'giữ sức khoẻ'],
  ])('flags "%s" for "%s" in every spelling', (reward, statement) => {
    for (const r of spellings(reward)) for (const s of spellings(statement)) expect(rewardMayConflict(r, s)).toBe(true);
  });

  it.each([
    ['Gạch chân câu thích nhất', 'đọc sách'],
    ['lướt tin 5 phút', 'đọc sách'],
    ['Uống trà sữa', 'đọc sách'],
    ['Nghe mưa rơi', 'tiết kiệm'],
    ['Đọc sách kèm cà phê', 'giữ sức khỏe'],
    ['Tắm nước ấm', 'ngủ đủ giấc'],
  ])('does not flag "%s" for "%s"', (reward, statement) => {
    expect(rewardMayConflict(reward, statement)).toBe(false);
  });
});

describe('parseTimedLine', () => {
  it.each([
    ['6h45 đánh răng', 'Đánh răng', 405],
    ['đánh răng 6:45', 'Đánh răng', 405],
    ['18g ăn tối', 'Ăn tối', 1080],
    ['18g30 ăn tối', 'Ăn tối', 1110],
    ['7 giờ 15 họp', 'Họp', 435],
    ['7 giờ họp', 'Họp', 420],
    ['06:30 Thức dậy', 'Thức dậy', 390],
    ['0h30 lên giường', 'Lên giường', 30],
    ['6h45: đánh răng', 'Đánh răng', 405],
    ['6h45 - đánh răng', 'Đánh răng', 405],
    ['họp lúc 9h', 'Họp', 540],
    ['họp lúc 9 giờ 15', 'Họp', 555],
    ['ăn sáng lúc 7', 'Ăn sáng', 420],
    ['ăn sáng vào lúc 7h30', 'Ăn sáng', 450],
    ['Lúc 6h45 đánh răng', 'Đánh răng', 405],
    ['7 giờ rưỡi ăn sáng', 'Ăn sáng', 450],
    ['7h tối ăn cơm', 'Ăn cơm', 1140],
    ['đi ngủ lúc 11 giờ đêm', 'Đi ngủ', 1380],
    ['ngủ trưa lúc 1h chiều', 'Ngủ trưa', 780],
    ['6g45 danh rang', 'Danh rang', 405],
    ['7 gio 15 hop', 'Hop', 435],
    ['hop luc 9h', 'Hop', 540],
    ['7giờ 15 họp', 'Họp', 435],
    ['13h chiều họp', 'Họp', 780],
    ['6 giờ kém 15 tập thể dục', 'Tập thể dục', 345],
    ['6h kém 15 tập thể dục', 'Tập thể dục', 345],
    ['6 giờ kém 15 phút tập thể dục', 'Tập thể dục', 345],
    ['tập thể dục lúc 6 giờ kém 15', 'Tập thể dục', 345],
    ['6 giờ kém 15 chiều chạy bộ', 'Chạy bộ', 1065],
    ['1 giờ kém 15 chiều họp', 'Họp', 765],
    ['0 giờ kém 5 đi ngủ', 'Đi ngủ', 1435],
    ['6 gio kem 15 tap the duc', 'Tap the duc', 345],
    ['8h kem dâu', 'Kem dâu', 480],
  ])('"%s" -> %s at %i', (input, label, timeMin) => {
    expect(parseTimedLine(input)).toEqual({ label, timeMin });
    expect(parseTimedLine(nfd(input))).toEqual({ label: label.normalize('NFC'), timeMin });
  });

  it.each([
    ['đọc sách 20 phút', 'Đọc sách 20 phút'],
    ['25h chạy', '25h chạy'],
    ['6h60 chạy', '6h60 chạy'],
    ['chạy bộ 1h30p', 'Chạy bộ 1h30p'],
    ['1 giờ 30 phút đọc sách', '1 giờ 30 phút đọc sách'],
    ['xem phim 2 tiếng', 'Xem phim 2 tiếng'],
    ['  pha   cà phê ', 'Pha cà phê'],
    ['đọc 2 trang', 'Đọc 2 trang'],
    ['6h45', '6h45'],
    ['6h5 chạy', '6h5 chạy'],
    ['6 giờ kém tập thể dục', '6 giờ kém tập thể dục'],
    ['6 giờ kém 60 tập', '6 giờ kém 60 tập'],
  ])('"%s" has no time and keeps the label "%s"', (input, label) => {
    expect(parseTimedLine(input)).toEqual({ label });
  });

  it('keeps digits inside the label when the time is at the end', () => {
    expect(parseTimedLine('đọc 2 trang lúc 6h')).toEqual({ label: 'Đọc 2 trang', timeMin: 360 });
  });
});

describe('parseClock', () => {
  it('reads the leading time, a bare hour included, and keeps what follows', () => {
    expect(parseClock('6h20', 'wake')).toEqual({ timeMin: 380, rest: '' });
    expect(parseClock('6', 'wake')).toEqual({ timeMin: 360, rest: '' });
    expect(parseClock('23h15', 'sleep')).toEqual({ timeMin: 1395, rest: '' });
    expect(parseClock('6h20 thức dậy', 'wake')).toEqual({ timeMin: 380, rest: 'thức dậy' });
    expect(parseClock('6h35   tắt báo thức', 'wake')).toEqual({ timeMin: 395, rest: 'tắt báo thức' });
  });

  it('reads 7 to 12 as the evening for bed time, unless the time names its part of the day', () => {
    expect(parseClock('11', 'sleep')).toEqual({ timeMin: 1380, rest: '' });
    expect(parseClock('11h', 'sleep')).toEqual({ timeMin: 1380, rest: '' });
    expect(parseClock('12', 'sleep')).toEqual({ timeMin: 0, rest: '' });
    expect(parseClock('11h sáng', 'sleep')).toEqual({ timeMin: 660, rest: '' });
    expect(parseClock('12h trưa', 'sleep')).toEqual({ timeMin: 720, rest: '' });
    expect(parseClock('11h đêm', 'sleep')).toEqual({ timeMin: 1380, rest: '' });
    // Waking up has no such reading.
    expect(parseClock('11', 'wake')).toEqual({ timeMin: 660, rest: '' });
  });

  it('reads minutes after a bare hour or a spaced "h", which a timed line would leave in its label', () => {
    for (const typed of ['6 30', '6.30', '6,30', '6h 30', '6 rưỡi', '6 ruoi']) {
      expect(parseClock(typed, 'wake')).toEqual({ timeMin: 390, rest: '' });
    }
    expect(parseClock('6 30 tắt báo thức', 'wake')).toEqual({ timeMin: 390, rest: 'tắt báo thức' });
    expect(parseClock('11 30', 'sleep')).toEqual({ timeMin: 1410, rest: '' });
  });

  it('reads a part of the day typed without diacritics only when it is all that follows the time', () => {
    expect(parseClock('6h sang', 'wake')).toEqual({ timeMin: 360, rest: '' });
    expect(parseClock('11h dem', 'sleep')).toEqual({ timeMin: 1380, rest: '' });
    expect(parseClock('11 sang', 'sleep')).toEqual({ timeMin: 660, rest: '' });
    expect(parseClock('12 dem', 'sleep')).toEqual({ timeMin: 0, rest: '' });
    expect(parseClock('7 toi', 'wake')).toEqual({ timeMin: 1140, rest: '' });
    // "tôi", typed without diacritics, and a line with diacritics keeps the word.
    expect(parseClock('6h toi tat bao thuc', 'wake')).toEqual({ timeMin: 360, rest: 'toi tat bao thuc' });
    expect(parseClock('6h sang nhà bà', 'wake')).toEqual({ timeMin: 360, rest: 'sang nhà bà' });
  });

  it('is null without a leading time', () => {
    expect(parseClock('sớm', 'wake')).toBeNull();
    expect(parseClock('25h', 'wake')).toBeNull();
    expect(parseClock('dậy lúc 6h', 'wake')).toBeNull();
    expect(parseClock('8 tiếng', 'sleep')).toBeNull();
  });

  it('is null when digits follow the time, rather than a line named by them', () => {
    expect(parseClock('6 5', 'wake')).toBeNull();
    expect(parseClock('6h 5', 'wake')).toBeNull();
  });
});

describe('splitCompound', () => {
  it('splits on the first " và ", " rồi " or ","', () => {
    expect(splitCompound('Dậy và đánh răng')).toEqual(['Dậy', 'Đánh răng']);
    expect(splitCompound('dậy và tắm')).toEqual(['Dậy', 'Tắm']);
    expect(splitCompound('Pha cà phê rồi đọc báo')).toEqual(['Pha cà phê', 'Đọc báo']);
    expect(splitCompound('Tắm, thay đồ')).toEqual(['Tắm', 'Thay đồ']);
    expect(splitCompound('Ăn sáng, rửa bát và đi làm')).toEqual(['Ăn sáng', 'Rửa bát và đi làm']);
    expect(splitCompound(nfd('Dậy và tắm'))).toEqual(['Dậy', 'Tắm']);
  });

  it('accepts unaccented separators only in an unaccented label', () => {
    expect(splitCompound('day va tam')).toEqual(['Day', 'Tam']);
    expect(splitCompound('Rời nhà đi làm')).toBeNull();
  });

  it('needs both parts to be at least 2 characters', () => {
    expect(splitCompound('A, đọc sách')).toBeNull();
    expect(splitCompound('Đọc sách, b')).toBeNull();
    expect(splitCompound('Đọc sách,')).toBeNull();
    expect(splitCompound('Đọc sách')).toBeNull();
  });

  it('never splits a decimal comma or inside parentheses', () => {
    expect(splitCompound('Uống 1,5 lít nước')).toBeNull();
    expect(splitCompound('Chạy 7,5km')).toBeNull();
    expect(splitCompound('Ăn sáng (bánh mì, sữa)')).toBeNull();
    expect(splitCompound('Ăn sáng (bánh mì và sữa)')).toBeNull();
    // A real separator after them still splits.
    expect(splitCompound('Uống 1,5 lít nước và tắm')).toEqual(['Uống 1,5 lít nước', 'Tắm']);
    expect(splitCompound('Ăn sáng (bánh mì, sữa), rửa bát')).toEqual(['Ăn sáng (bánh mì, sữa)', 'Rửa bát']);
    // A list with a space after the comma is still a list.
    expect(splitCompound('Chạy 5, 10 phút giãn cơ')).toEqual(['Chạy 5', '10 phút giãn cơ']);
  });
});

describe('suggestTwoMinute', () => {
  it.each([
    ['Đọc sách 20 phút', 'Mở sách, đọc 1 trang'],
    ['Chạy bộ 5 km', 'Mang giày chạy, ra tới cửa'],
    ['Viết nhật ký', 'Viết 1 câu'],
    ['Code dự án riêng', 'Mở editor, viết 1 dòng'],
    ['Lập trình Python 30 phút', 'Mở editor, viết 1 dòng'],
    ['Học tiếng Anh 15 phút', 'Mở app, học 1 từ'],
    ['Học piano', 'Mở tài liệu ra'],
    ['Thiền 10 phút', 'Ngồi yên, hít thở 3 lần'],
    ['Tập thiền', 'Ngồi yên, hít thở 3 lần'],
    ['Tập yoga 20 phút', 'Trải thảm, làm 1 động tác'],
    ['Giãn cơ 10 phút', 'Trải thảm, làm 1 động tác'],
    ['Dọn nhà', 'Dọn 1 món đồ'],
    ['Uống nước đủ 2 lít', 'Rót 1 cốc nước'],
  ])('"%s" first suggests "%s" in every spelling', (behavior, first) => {
    expect(suggestTwoMinute(behavior)[0]).toBe(first);
    expect(suggestTwoMinute(nfd(behavior))[0]).toBe(first);
    expect(suggestTwoMinute(foldVi(behavior))[0]).toBe(first);
  });

  it('adds the fallback as a second suggestion and never more than 2', () => {
    expect(suggestTwoMinute('Đọc sách 20 phút')).toEqual(['Mở sách, đọc 1 trang', 'Chuẩn bị để đọc sách']);
    for (const b of ['Đọc sách 20 phút', 'Chạy bộ', 'Đàn guitar']) expect(suggestTwoMinute(b).length).toBeLessThanOrEqual(2);
  });

  it('falls back to "Chuẩn bị để …" with amounts stripped', () => {
    expect(suggestTwoMinute('Đàn guitar 30 phút mỗi ngày')).toEqual(['Chuẩn bị để đàn guitar']);
    expect(suggestTwoMinute('Hít đất 20 cái')).toEqual(['Chuẩn bị để hít đất']);
    expect(suggestTwoMinute('YouTube học nấu ăn')[1] ?? '').toBe('Chuẩn bị để YouTube học nấu ăn');
  });

  it('does not take ăn chay for chạy, đơn for dọn or tập trung for tập', () => {
    expect(suggestTwoMinute('Ăn chay')).toEqual(['Chuẩn bị để ăn chay']);
    expect(suggestTwoMinute('Điền đơn')).toEqual(['Chuẩn bị để điền đơn']);
    expect(suggestTwoMinute('Tập trung làm việc 25 phút')).toEqual(['Chuẩn bị để tập trung làm việc']);
  });

  it('returns nothing for an empty behavior', () => {
    expect(suggestTwoMinute('')).toEqual([]);
    expect(suggestTwoMinute('20 phút')).toEqual([]);
  });
});

describe('keywords', () => {
  const phone = keywords(['điện thoại', 'lướt']);

  it('matches whole words, any spacing, case and NFD', () => {
    expect(phone('Lướt  Điện   thoại')).toBe(true);
    expect(phone(nfd('Lướt điện thoại'))).toBe(true);
    expect(phone('điện thoại bàn')).toBe(true);
    expect(phone('lướtt')).toBe(false);
    expect(keywords(['tv'])('Xem TV.')).toBe(true);
    expect(keywords(['tv'])('tvshow')).toBe(false);
  });

  it('accent rule: accented input must carry the keyword’s own diacritics', () => {
    const drink = keywords(['nhậu', 'bia']);
    expect(drink('Cãi nhau với con')).toBe(false);
    expect(drink('Đọc bìa sách')).toBe(false);
    expect(drink('Đi nhậu')).toBe(true);
    expect(keywords(['phim'])('Gõ phím')).toBe(false);
    expect(keywords(['kẹo'])('Kéo chăn ngủ tiếp')).toBe(false);
  });

  it('accent rule: input typed without diacritics matches the folded keyword', () => {
    expect(keywords(['nhậu', 'bia'])('nhau bia')).toBe(true);
    expect(phone('luot dien thoai')).toBe(true);
    expect(keywords(['kẹo'])('keo')).toBe(true);
  });

  it("at: 'start' matches only a phrase that opens the text, judging accents on the whole line", () => {
    const first = keywords(['không', 'tránh', 'chỉ'], { at: 'start' });
    expect(first('Không mua đồ ngọt')).toBe(true);
    expect(first('“Tránh” mở tủ lạnh')).toBe(true);
    expect(first('khong mua do ngot')).toBe(true);
    expect(first('Đặt sạc ngoài phòng, không mang vào')).toBe(false);
    expect(first('Chi tiêu ít hơn')).toBe(false);
    expect(first('Chỉnh lại báo thức')).toBe(false);
    expect(first('')).toBe(false);
  });
});

describe('trailing trims', () => {
  /** Short strings over two letters, spaces and every trimmed mark, from a seeded LCG. */
  function samples(n: number): string[] {
    let x = 11;
    const r = () => {
      x = (x * 1664525 + 1013904223) >>> 0;
      return x / 2 ** 32;
    };
    const alphabet = ['x', 'y', ' ', '.', ',', ';', ':', '!', '?', '…', '-', '–', '—'];
    return Array.from({ length: n }, () =>
      Array.from({ length: Math.floor(r() * 10) }, () => alphabet[Math.floor(r() * alphabet.length)]).join(''),
    );
  }

  it('samePlace compares the same places as before', () => {
    // placeKey before the lookbehind, kept only as the reference.
    const oldKey = (s: string) =>
      normalizeVi(s)
        .replace(/[.!?…;,:]+$/u, '')
        .trim()
        .replace(/^(?:ở|tại)(?:\s+|$)/u, '');
    const oldSame = (a: string, b: string) => oldKey(a) !== '' && oldKey(a) === oldKey(b);
    const places = [...samples(80), 'ở nhà.', 'nhà', 'Tại bàn ăn!?', 'bàn ăn'].flatMap((s) => [s, `ở ${s}`]);
    for (const a of places) for (const b of places) expect(samePlace(a, b), `${a} | ${b}`).toBe(oldSame(a, b));
  });

  it('the "Chuẩn bị để …" fallback drops the same trailing separators as before', () => {
    for (const b of samples(400)) {
      const core = b.replace(/\s+/gu, ' ').trim().replace(/[\s,.;:\-–—]+$/u, '');
      expect(suggestTwoMinute(b), b).toEqual(core ? [`Chuẩn bị để ${core}`] : []);
    }
  });

  it('a time at the end of a line leaves the label without its separators', () => {
    expect(parseTimedLine('đánh răng, 6:45')).toEqual({ label: 'Đánh răng', timeMin: 405 });
    expect(parseTimedLine('đánh răng - ; 6:45')).toEqual({ label: 'Đánh răng', timeMin: 405 });
    expect(parseTimedLine('a.b – 6:45')).toEqual({ label: 'A.b', timeMin: 405 });
    expect(parseTimedLine(', ; 6:45')).toEqual({ label: ', ; 6:45' });
  });

  it('stays linear on a long run of separators inside the text', () => {
    const marks = `a${'.'.repeat(200_000)}b`;
    const separators = `a${' ,'.repeat(100_000)}b`;
    const runs: [string, () => unknown][] = [
      ['samePlace', () => samePlace(marks, 'nhà')],
      ['suggestTwoMinute', () => suggestTwoMinute(separators)],
      ['parseTimedLine', () => parseTimedLine(`${separators} 6:45`)],
    ];
    for (const [name, run] of runs) {
      const started = performance.now();
      run();
      expect(performance.now() - started, name).toBeLessThan(500);
    }
  });
});
