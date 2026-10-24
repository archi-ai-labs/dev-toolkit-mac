// UI strings for the "identities" area. Plain strings, or functions for interpolation.
// Owned by the identities feature; every string must pass src/copy/copy.test.ts.
// The prefix "Tôi là người", "Vì sao?", Lưu, Hủy, Viết lại and Đã hiểu live in common.ts.

export const identities = {
  title: 'Người bạn đang trở thành',

  /** The statement as one line, also the identity detail title. */
  statement: (statement: string) => `Tôi là người ${statement}`,
  /** Under the big number on a person's card: every time one of their habits was done. */
  countUnit: 'lần',
  /** After the seven dots on a person's card, and how the dots read. */
  thisWeek: 'tuần này',
  weekLabel: (days: number) => (days > 0 ? `Tuần này đã làm ${days} ngày` : 'Tuần này chưa làm ngày nào'),
  total: (n: number) => `Tổng cộng ${n} lần`,
  /** Read after a habit's name when it is done today; the filled check says it to the eye. */
  doneToday: 'đã làm hôm nay',

  /** Accessible name of an identity's habit list. */
  habitsLabel: (statement: string) => `Thói quen cho người ${statement}`,
  paused: 'Đang tạm dừng',
  resume: 'Tiếp tục',
  /** Several "Tiếp tục" buttons can share a screen; the name says which habit. */
  resumeLabel: (habit: string) => `Tiếp tục: ${habit}`,
  addHabit: 'Thêm thói quen cho người này',

  /** Live break plans (SPEC §13.2): under their identity, after its habits, or in the "Đang bớt" group. */
  planRow: (label: string) => `Bớt: ${label}`,
  planSub: (n: number) => `Đã tránh ${n} lần`,
  plansHeading: 'Đang bớt',

  /** v1.2 (SPEC §14.4 T2, §14.7): the top row and the "Nhìn lại" section. */
  reflect: {
    topRow: 'Nhìn lại tuần',
    /** formatDayMonth(from), formatDayMonth(to). */
    topSub: (from: string, to: string) => `${from} đến ${to}`,
    heading: 'Nhìn lại',
    day: 'Kể lại ngày bình thường',
    /** formatDateNumeric(latestRun.on). */
    daySub: (date: string) => `Lần trước: ${date}`,
    dayNever: 'Chưa có lần nào',
    history: 'Các lần nhìn lại trước',
    historyWeek: (from: string, to: string) => `Tuần từ ${from} đến ${to}`,
    historyRun: (date: string) => `Kể lại ngày bình thường, ${date}`,
  },

  addIdentity: 'Thêm câu “Tôi là người…”',
  empty: 'Bạn chưa viết câu “Tôi là người…” nào.',
  writeFirst: 'Viết câu đầu tiên',
  archivedGroup: 'Đã cất',

  statementPlaceholder: 'đọc sách',
  statementMissing: 'Viết vài chữ sau “Tôi là người”.',
  outcomeWarning:
    'Câu này giống một kết quả muốn đạt hơn là một kiểu người. Thử viết về việc bạn sẽ làm đều đặn, ví dụ: “Tôi là người vận động mỗi ngày”.',
  keepStatement: 'Giữ câu này',

  detail: {
    outcomeToggle: 'Kết quả mong muốn (không bắt buộc)',
    outcomeLabel: 'Kết quả mong muốn',
    outcomePlaceholder: 'giảm 5 kg trước Tết',
    saved: 'Đã lưu.',
    habitsHeading: 'Thói quen',
    noHabits: 'Chưa có thói quen nào cho người này.',
    archive: 'Cất đi',
    archiveTitle: 'Cất câu này đi?',
    archiveBody: 'Câu này sẽ chuyển xuống nhóm Đã cất ở cuối trang. Các lần đã làm vẫn được giữ và bạn có thể lấy lại câu này lúc nào cũng được.',
    archiveBlockedTitle: (n: number) => `Câu này còn ${n} thói quen.`,
    archiveBlockedBody: 'Trước khi cất, hãy chuyển các thói quen đó sang câu khác hoặc thôi chúng. Mở từng thói quen rồi chọn Sửa hoặc Thôi thói quen này.',
    archived: 'Đã cất câu này.',
    archivedNote: 'Câu này đang ở nhóm Đã cất. Các lần đã làm vẫn được giữ.',
    restore: 'Lấy lại',
    restored: 'Đã lấy lại câu này.',
  },
} as const;
