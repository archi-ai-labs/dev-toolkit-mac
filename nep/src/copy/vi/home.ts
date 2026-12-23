// UI strings for Hôm nay, where the Habits page opens: the dial, the list and the empty day.
// Every string must pass src/copy/copy.test.ts; the English is in copy/en.ts.
export const home = {
  title: 'Hôm nay',
  left: (n: number) => `Còn ${n} việc`,
  /** Under the number in the middle of the dial. */
  leftWord: 'việc còn lại',
  /** Above the hour of the next one, under the dial. */
  next: 'Kế tiếp',
  now: (time: string) => `Bây giờ ${time}`,
  allDone: 'Xong hết hôm nay',
  nothingDue: 'Hôm nay không có việc nào',
  doneOf: (done: number, all: number) => `Đã làm ${done} trong ${all}`,
  /** The buttons on the dial, as a group. */
  dialLabel: 'Thói quen theo giờ',
  /** A button on the dial: "07:00, Đọc 1 trang sách". */
  at: (time: string, action: string) => `${time}, ${action}`,

  group: { late: 'Đã quá giờ', upcoming: 'Sắp tới', done: 'Đã xong', off: 'Hôm nay nghỉ', plans: 'Đang bớt' },
  /** What a row says when it is not due, instead of what comes before it. */
  offWhy: { skipped: 'Đã chọn nghỉ', notScheduled: 'Không có lịch', beforeStart: 'Chưa bắt đầu', paused: 'Đang tạm dừng' },
  after: { action: (label: string) => `Sau khi ${label}`, event: (label: string) => `Khi ${label}` },
  missedTwice: 'Lỡ hai lần, chỉnh cho nhẹ hơn',
  /** The same on a one-line row. */
  missedTwiceShort: 'Lỡ hai lần',

  /** The folds of a long list. */
  early: (n: number, from: string) => `${n} việc sớm hơn, từ ${from}`,
  later: (n: number, to: string | undefined) => (to ? `${n} việc nữa, đến ${to}` : `${n} việc nữa`),
  /** A number on the dial: what it holds. */
  many: (n: number, kind: 'late' | 'upcoming' | 'done', from: string, to: string) =>
    `${n} việc ${{ late: 'đã quá giờ', upcoming: 'sắp tới', done: 'đã xong' }[kind]}, từ ${from} đến ${to}`,

  /** The seven squares, oldest first. `parts` is weekday and state, ready to read. */
  weekName: (parts: string) => `Bảy ngày qua: ${parts}`,
  weekDay: ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'],
  weekState: { done: 'đã làm', missed: 'lỡ', rest: 'nghỉ', open: 'chưa ghi', off: 'không có lịch', today: 'hôm nay chưa làm' },

  addWithBuddy: 'Thêm với buddy',
  addYourself: 'Tự thêm từng bước',
  tellBuddy: 'Kể với buddy',
  /** Put in the buddy's box, not sent. */
  askWords: 'Thêm thói quen: ',
  buddyOff: 'Bật buddy trong Cài đặt › Thử nghiệm để thêm bằng chat.',

  emptyTitle: 'Hôm nay bạn muốn thử việc nhỏ nào?',
  starters: [
    { icon: 'book', action: 'Đọc 1 trang sách', when: 'Sau khi pha cà phê', words: 'Thêm thói quen: đọc 1 trang sách sau khi pha cà phê' },
    { icon: 'walk', action: 'Đi 100 bước', when: 'Sau bữa trưa', words: 'Thêm thói quen: đi 100 bước sau bữa trưa' },
    { icon: 'notebook', action: 'Viết 1 dòng vào sổ', when: 'Trước khi đi ngủ', words: 'Thêm thói quen: viết 1 dòng vào sổ trước khi đi ngủ' },
  ],
} as const;
