// UI strings for the "review" area: the Ngày offer and R1 Nhìn lại tuần (SPEC §14.2, §14.4, §14.7).
// Owned by the review feature; every string must pass src/copy/copy.test.ts. Verbatim from §14.7.
// Reflection, not a report card: no weekly total, no "n trong 7", no comparison with another week.

export const review = {
  // ----- Ngày offer -----
  offer: 'Một tuần đã qua. Bạn có thể dành khoảng một phút để nhìn lại.',
  offerSunday: 'Tuần này sắp qua. Bạn có thể dành khoảng một phút để nhìn lại.',
  offerOpen: 'Nhìn lại tuần',
  offerLater: 'Để sau',
  /** Accessible name of offerLater: the backup reminder below it also has a "Để sau". */
  offerLaterName: 'Để sau, nhìn lại tuần',
  offerLaterToast: 'Bạn vẫn có thể nhìn lại tuần này ở mục Bản thân.',
  notYet: 'Chưa có tuần nào để nhìn lại. Khi thói quen đầu tiên đã có vài ngày, bạn sẽ nhìn lại tuần ở đây.',

  // ----- R1 -----
  title: 'Nhìn lại tuần qua',
  /** formatDayMonth(from), formatDayMonth(to). */
  titlePast: (from: string, to: string) => `Tuần từ ${from} đến ${to}`,
  /** formatDayMonth(from), formatDayMonth(to). */
  lead: (from: string, to: string) => `Từ ${from} đến ${to}.`,
  leadToday: (from: string) => `Từ ${from} đến hôm nay.`,
  pastLead: 'Những gì bạn đã ghi cho tuần này.',
  lastNext: (text: string) => `Tuần trước bạn định thử: “${text}”`,

  weekHeading: 'Tuần qua',
  identityRow: (statement: string) => `Tôi là người ${statement}`,
  identityEditName: (statement: string) => `Sửa câu: Tôi là người ${statement}`,
  votesStripLabel: (total: number, n: number, statement: string) =>
    `${total} phiếu cho người ${statement}, ${n} lần trong tuần qua`,
  votesTotal: (total: number) => `Tổng cộng ${total} phiếu cho người này.`,
  votesKept: (total: number) => `Tổng cộng ${total} phiếu cho người này, không mất phiếu nào.`,
  votesZero: 'Chưa có phiếu nào. Mỗi lần làm sẽ là một phiếu cho người này.',
  identityNote: 'Câu “Tôi là người…” không cần giữ mãi. Thấy không còn hợp với mình, bạn sửa lại lúc nào cũng được.',

  /** Habit sub lines on R1, joined by copy/reviewLines.habitWeekLine (at most two sentences). */
  habit: {
    done: (n: number) => `Đã làm ${n} lần trong tuần qua.`,
    none: 'Tuần qua chưa làm lần nào. Chỉ cần làm một lần là đã bắt đầu lại.',
    unlogged: 'Tuần qua chưa ghi ngày nào.',
    /** Rest days logged, no done or missed day, nothing left unanswered. */
    rested: 'Tuần qua bạn đã ghi nghỉ, không tính là lỡ.',
    /** Rest days logged, no done or missed day, and some days still unanswered. */
    restedPart: 'Tuần qua có ngày bạn ghi nghỉ, có ngày chưa ghi.',
    /** Sunday review: the week's only scheduled day is today, still open. */
    onlyToday: 'Tuần qua chỉ hôm nay có lịch, và bạn chưa ghi.',
    noSchedule: 'Không có lịch trong tuần qua.',
    paused: 'Tạm dừng cả tuần.',
    nowMissedTwice: 'Hai lần gần đây đều lỡ. Mở để chọn cách làm nhẹ hơn.',
    recovered: (n: number) => `Đã quay lại ngay sau khi lỡ: ${n} lần.`,
    adviceCue: 'Có thể thử gắn thói quen này sau một việc khác.',
    upgrade: 'Nâng lên một chút',
    shrink: 'Thu nhỏ lại',
    /** Accessible name of the advice button: "Nâng lên một chút: {current level text}". */
    adviceName: (action: string, text: string) => `${action}: ${text}`,
  },

  plansHeading: 'Đang bớt',
  /** Plan sub lines, joined by copy/reviewLines.planWeekLine. */
  plan: {
    row: (label: string) => `Bớt: ${label}`,
    avoided: (n: number) => `Đã tránh ${n} lần trong tuần qua.`,
    quiet: 'Tuần qua chưa ghi gì cho kế hoạch này.',
    /** The week has events (slips with no note) and nothing else to say: no slip count. */
    logged: 'Tuần qua có lúc bạn lỡ làm.',
  },

  dayHeading: 'Ngày bình thường',
  /** formatDateNumeric(lastRun.on). */
  dayDue: (date: string) => `Lần trước bạn kể lại ngày bình thường vào ${date}. Từ đó đến giờ có gì đổi không?`,
  dayNever: 'Ngày bình thường của bạn có gì đổi không?',
  dayOpen: 'Kể lại ngày bình thường',

  notesHeading: 'Vài dòng ghi lại (không bắt buộc)',
  helpedLabel: 'Điều gì đã giúp bạn trong tuần qua?',
  helpedPlaceholder: 'Ví dụ: để sách sẵn trên bàn ăn',
  hardLabel: 'Điều gì làm bạn thấy khó?',
  hardPlaceholder: 'Ví dụ: hai tối về muộn',
  nextLabel: 'Tuần tới bạn muốn thử chỉnh gì?',
  nextPlaceholder: 'Ví dụ: giãn cơ ngay sau khi thay quần áo',

  empty: 'Tuần qua chưa có thói quen nào để nhìn lại. Bạn vẫn có thể ghi vài dòng.',
  why: 'Vì sao nên nhìn lại?',
  done: 'Xong',
  saved: 'Đã lưu lần nhìn lại.',
  /** Xong when the save is refused, e.g. R1 left open past the day after its week closed. */
  notSaved: 'Không lưu được lần nhìn lại này.',
} as const;
