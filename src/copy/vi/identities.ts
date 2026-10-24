// UI strings for the "identities" area. Plain strings, or functions for interpolation.
// Owned by the identities feature; every string must pass src/copy/copy.test.ts.
// The prefix "Tôi là người", "Vì sao?", Lưu, Hủy, Viết lại and Đã hiểu live in common.ts.

export const identities = {
  title: 'Người bạn đang trở thành',
  /** Under the title: what a phiếu is, before the first count uses the word. */
  lead: 'Mỗi lần bạn làm một thói quen là một phiếu cho người bạn muốn trở thành. Mỗi phiếu là một nét gạch bên dưới.',
  /** The lead with no active identity: no strokes "bên dưới" to point at, yet "phiếu" still needs saying. */
  leadNoStrokes: 'Mỗi lần bạn làm một thói quen là một phiếu cho người bạn muốn trở thành.',
  /** The link to the phieu card, which says why a check-off is called a vote. */
  why: 'Vì sao gọi là phiếu?',

  /** The statement as one line, also the identity detail title. */
  statement: (statement: string) => `Tôi là người ${statement}`,
  /** role="img" name of the tally field (SPEC §8.6). */
  tallyLabel: (total: number, statement: string) => `${total} phiếu cho người ${statement}`,
  /** Above the field when the oldest strokes do not fit. */
  hiddenVotes: (n: number) => `Trước đó còn ${n} phiếu nữa`,
  total: (n: number) => `Tổng cộng ${n} phiếu`,
  pace: (p7: number, p30: number) => `Đã làm ${p7} lần trong 7 ngày qua, ${p30} lần trong 30 ngày qua`,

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
    daySub: (date: string) => `Lần trước: ${date}. Kể lại để xem điều gì đã đổi.`,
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
    archiveBody: 'Câu này sẽ chuyển xuống nhóm Đã cất ở cuối trang. Các phiếu đã có vẫn được giữ và bạn có thể lấy lại câu này lúc nào cũng được.',
    archiveBlockedTitle: (n: number) => `Câu này còn ${n} thói quen.`,
    archiveBlockedBody: 'Trước khi cất, hãy chuyển các thói quen đó sang câu khác hoặc thôi chúng. Mở từng thói quen rồi chọn Sửa hoặc Thôi thói quen này.',
    archived: 'Đã cất câu này.',
    archivedNote: 'Câu này đang ở nhóm Đã cất. Các phiếu đã có vẫn được giữ.',
    restore: 'Lấy lại',
    restored: 'Đã lấy lại câu này.',
  },
} as const;
