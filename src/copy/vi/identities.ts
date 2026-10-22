// UI strings for the "identities" area. Plain strings, or functions for interpolation.
// Owned by the identities feature; every string must pass src/copy/copy.test.ts.
// The prefix "Tôi là người", "Vì sao?", Lưu, Hủy, Viết lại and Đã hiểu live in common.ts.

export const identities = {
  title: 'Bạn đang trở thành',

  /** The statement as one line, also the identity detail title. */
  statement: (statement: string) => `Tôi là người ${statement}`,
  /** role="img" name of the tally field (SPEC §8.6). */
  tallyLabel: (total: number, statement: string) => `${total} phiếu cho người ${statement}`,
  /** Above the field when the oldest strokes do not fit. */
  hiddenVotes: (n: number) => `Cùng ${n} phiếu trước đó`,
  total: (n: number) => `Tổng cộng ${n} phiếu`,
  pace: (p7: number, p30: number) => `Nhịp gần đây: ${p7} lần trong 7 ngày, ${p30} lần trong 30 ngày`,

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

  addIdentity: 'Thêm một người',
  empty: 'Bạn chưa viết câu “Tôi là người…” nào.',
  writeFirst: 'Viết câu đầu tiên',
  archivedGroup: 'Đã cất',

  statementPlaceholder: 'đọc sách',
  statementMissing: 'Viết vài chữ sau “Tôi là người”.',
  outcomeWarning:
    'Câu này nghe giống một kết quả. Thử viết về người làm được điều đó, ví dụ: “Tôi là người vận động mỗi ngày”.',
  keepStatement: 'Giữ câu này',

  detail: {
    outcomeToggle: 'Kết quả mong muốn (không bắt buộc)',
    outcomeLabel: 'Kết quả mong muốn',
    outcomePlaceholder: 'giảm 5 kg trước Tết',
    saved: 'Đã lưu.',
    habitsHeading: 'Thói quen',
    noHabits: 'Chưa có thói quen nào cho người này.',
    archive: 'Cất đi',
    archiveTitle: 'Cất người này đi?',
    archiveBody: 'Phiếu đã có vẫn được giữ.',
    archiveBlockedTitle: (n: number) => `Còn ${n} thói quen cho người này.`,
    archiveBlockedBody: 'Hãy chuyển chúng sang người khác hoặc thôi chúng trước.',
    archived: 'Đã cất người này.',
    archivedNote: 'Đã cất người này. Phiếu đã có vẫn được giữ.',
    restore: 'Lấy lại',
    restored: 'Đã lấy lại người này.',
  },
} as const;
