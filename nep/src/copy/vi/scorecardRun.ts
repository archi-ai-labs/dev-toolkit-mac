// UI strings for the "scorecardRun" area: S1–S3 Kể lại ngày bình thường (SPEC §14.4, §14.7).
// Owned by the scorecard re-run feature; every string must pass src/copy/copy.test.ts. Verbatim from
// §14.7. Awareness, never a score: no before/after totals on S3, no green or red words.

export const scorecardRun = {
  listTitle: 'Ngày bình thường của bạn bây giờ',
  /** formatDateNumeric(latestRun.on). */
  listLead: (date: string) =>
    `Lần trước bạn kể lại ngày bình thường vào ${date}. Thêm việc mới, xóa việc không còn làm. Chưa cần đánh giá.`,
  listLeadFirst: 'Thêm việc mới, xóa việc không còn làm. Chưa cần đánh giá.',
  next: 'Tiếp',
  keepRest: 'Bỏ qua phần còn lại',
  finish: 'Xem thay đổi',
  failed: 'Chưa lưu được lần kể lại này. Hãy thử lại.',

  diff: {
    title: 'Ngày bình thường đã đổi thế nào',
    /** formatDateNumeric(prev.on). */
    lead: (date: string) => `So với lần bạn kể lại ngày vào ${date}.`,
    changed: 'Đánh giá đã đổi',
    added: 'Việc mới trong ngày',
    gone: 'Không còn trong ngày',
    habitsAdded: 'Thói quen mới gắn vào ngày',
    habitsRetired: 'Thói quen đã thôi',
    plansStarted: 'Việc đã bắt đầu bớt',
    plansStartedRow: (label: string) => `Bớt: ${label}`,
    /** Ratings are vi.common.ratingSpoken, or vi.onboarding.rate.unrated for null. */
    fromTo: (before: string, now: string) => `Trước đây: ${before}. Bây giờ: ${now}`,
    from: (rating: string) => `Trước đây: ${rating}`,
    addedRating: (rating: string) => `Đánh giá: ${rating}`,
    renamed: (old: string) => `Trước đây tên là “${old}”`,
    planLive: 'Đang bớt việc này',
    planEnded: 'Kế hoạch bớt việc này đã kết thúc',
    unchanged: (n: number) => `${n} việc giữ nguyên như lần trước.`,
    nothing: 'Ngày bình thường của bạn vẫn như lần trước.',
    first: 'Đây là lần đầu bạn lưu lại ngày này. Lần sau, Dev Buddy sẽ cho bạn thấy những gì đã đổi.',
    note: 'Không có thay đổi nào là đúng hay sai. Thấy ngày của mình đổi ra sao đã là đủ.',
    why: 'Vì sao cần ghi lại ngày?',
    done: 'Xong',
  },
} as const;
