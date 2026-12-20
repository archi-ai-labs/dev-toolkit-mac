import { describe, expect, it } from 'vitest';
import { ACTIVITY_ICONS, autoIcon, ICON_KEYWORDS, isEntryIcon, shownIcon, type ActivityIcon } from './activityIcon';
import { foldVi, normalizeVi } from './text';

describe('activity icon keywords', () => {
  it('gives every icon keywords, written lowercase with their diacritics', () => {
    for (const icon of ACTIVITY_ICONS) {
      expect(ICON_KEYWORDS[icon].length, icon).toBeGreaterThan(0);
      for (const k of ICON_KEYWORDS[icon]) expect(k, icon).toBe(normalizeVi(k));
    }
  });

  it('puts each keyword on one icon only, as matched with and without diacritics', () => {
    // The forms autoIcon compares: words only, and folded for labels typed without diacritics.
    const words = (s: string) => s.replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
    for (const form of [normalizeVi, foldVi]) {
      const owner = new Map<string, ActivityIcon>();
      for (const icon of ACTIVITY_ICONS) {
        for (const k of ICON_KEYWORDS[icon]) {
          const key = words(form(k));
          // A one-word keyword with diacritics is never matched folded (see autoIcon).
          if (form === foldVi && !k.includes(' ') && key !== words(normalizeVi(k))) continue;
          const other = owner.get(key);
          expect(other === undefined || other === icon, `"${key}" on ${other} and ${icon}`).toBe(true);
          owner.set(key, icon);
        }
      }
    }
  });

  it('knows the stored values: the icons and the plain node, nothing else', () => {
    expect(isEntryIcon('bed')).toBe(true);
    expect(isEntryIcon('dot')).toBe(true);
    expect(isEntryIcon('rocket')).toBe(false);
    expect(isEntryIcon(undefined)).toBe(false);
    expect(isEntryIcon(3)).toBe(false);
  });
});

describe('autoIcon', () => {
  it.each<[string, ActivityIcon]>([
    // the sample day (SPEC §6)
    ['Lướt điện thoại trên giường', 'phone'],
    ['Đánh răng', 'toothbrush'],
    ['Pha cà phê', 'coffee'],
    ['Ăn sáng cùng gia đình', 'meal'],
    ['Chạy xe đi làm', 'motorbike'],
    ['Ngồi vào bàn, mở laptop', 'laptop'],
    ['Họp đầu ngày', 'meeting'],
    ['Pha trà giữa buổi', 'tea'],
    ['Gập laptop đi ăn trưa', 'meal'],
    ['Ăn trưa cùng đồng nghiệp', 'meal'],
    ['Lướt mạng xã hội sau bữa trưa', 'social'],
    ['Họp nhóm buổi chiều', 'meeting'],
    ['Đứng dậy rót nước', 'water'],
    ['Hết giờ làm', 'briefcase'],
    ['Về đến nhà', 'home'],
    ['Ăn tối', 'meal'],
    ['Xem YouTube trên sofa', 'tv'],
    ['Lên giường', 'bed'],
    // the memory-jogger chips (O2)
    ['Tắt báo thức', 'alarm'],
    ['Uống cốc nước', 'water'],
    ['Tắm', 'shower'],
    ['Ra khỏi nhà', 'home'],
    ['Rửa bát', 'dishes'],
    ['Sạc điện thoại', 'phone'],
    // the sample habits' two-minute texts
    ['Mở sách, đọc 1 trang', 'book'],
    ['Viết 1 dòng vào sổ', 'journal'],
    ['Trải thảm, giãn cơ 1 động tác', 'yoga'],
    ['Rót cốc nước để sẵn cạnh giường', 'water'],
    ['Đọc lại 1 đoạn code của mình', 'code'],
    ['Đứng dậy đi 100 bước', 'walk'],
  ])('%s -> %s', (label, icon) => {
    expect(autoIcon(label)).toBe(icon);
  });

  it('prefers the longest keyword, then the one nearer the start', () => {
    expect(autoIcon('Tắm cho con')).toBe('kid');
    expect(autoIcon('Làm việc nhà')).toBe('broom');
    expect(autoIcon('Đi bộ đi làm')).toBe('walk');
    expect(autoIcon('Xem bóng đá')).toBe('tv');
    expect(autoIcon('Sữa rửa mặt')).toBe('faceWash');
    expect(autoIcon('Công việc nhà')).toBe('broom');
    expect(autoIcon('Dọn bàn làm việc')).toBe('broom');
    expect(autoIcon('Khởi động máy tính')).toBe('laptop');
    expect(autoIcon('Khởi động ngày mới')).toBeUndefined();
    // Equal length: the first one in the label.
    expect(autoIcon('Tắm rồi ngủ')).toBe('shower');
    expect(autoIcon('Ngủ sau khi tắm')).toBe('bed');
  });

  it('matches whole words, with their own diacritics', () => {
    expect(autoIcon('Bánh mì')).toBe('banhMi');
    expect(autoIcon('Ăn mì tôm')).toBe('noodles');
    expect(autoIcon('Kiểm tra email')).toBe('mail');
    expect(autoIcon('Kiểm tra')).toBeUndefined();
    expect(autoIcon('Tâm sự với bạn')).toBeUndefined();
    expect(autoIcon('Hút thuốc')).toBeUndefined();
    // A keyword inside a longer word is not that word.
    expect(autoIcon('Uống cafein')).toBeUndefined();
    expect(autoIcon('Đọc Gmail')).toBeUndefined();
  });

  it('reads labels typed without diacritics, in any case, with punctuation', () => {
    expect(autoIcon('danh rang')).toBe('toothbrush');
    expect(autoIcon('len giuong')).toBe('bed');
    expect(autoIcon('ĐÁNH RĂNG!')).toBe('toothbrush');
    expect(autoIcon('Viết to-do cho mai')).toBe('notebook');
    expect(autoIcon(foldVi('Chạy bộ quanh hồ'))).toBe('run');
    expect(autoIcon('di tam')).toBe('shower');
    expect(autoIcon('an pho')).toBe('noodles');
    expect(autoIcon('review code')).toBe('code');
  });

  it('does not read a one-word keyword into a label typed without diacritics, where it is another word', () => {
    // cùng (cúng), hộp (họp), về (vẽ), sạch (sách), sửa (sữa), tra (trà), tâm (tắm)
    for (const label of ['di choi cung ban', 'chuan bi hop com', 'di ve', 'lam sach bep', 'sua soan', 'kiem tra', 'tam su']) {
      expect(autoIcon(label), label).toBeUndefined();
    }
  });

  it('finds nothing in a label it has no word for', () => {
    expect(autoIcon('Gọi cho mẹ')).toBeUndefined();
    expect(autoIcon('')).toBeUndefined();
  });
});

describe('shownIcon', () => {
  it('takes the picked icon, else the label’s, else the plain node', () => {
    expect(shownIcon({ label: 'Lên giường', icon: 'pillow' })).toBe('pillow');
    expect(shownIcon({ label: 'Lên giường', icon: 'dot' })).toBe('dot');
    expect(shownIcon({ label: 'Lên giường' })).toBe('bed');
    expect(shownIcon({ label: 'Gọi cho mẹ' })).toBe('dot');
  });

  it('falls back to `also` (a habit’s full behavior) before the plain node', () => {
    expect(shownIcon({ label: 'Làm 1 lần' }, 'Chạy bộ 20 phút')).toBe('run');
    expect(shownIcon({ label: 'Mở sách' }, 'Chạy bộ 20 phút')).toBe('book');
    expect(shownIcon({ label: 'Làm 1 lần', icon: 'dot' }, 'Chạy bộ 20 phút')).toBe('dot');
    expect(shownIcon({ label: 'Làm 1 lần' }, 'Gọi cho mẹ')).toBe('dot');
  });
});
