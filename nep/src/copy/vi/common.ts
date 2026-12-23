// Strings shared across features. Feature-specific copy lives in its own file next to this one.
export const common = {
  appName: 'Nếp',
  next: 'Tiếp',
  back: 'Quay lại',
  close: 'Đóng',
  save: 'Lưu',
  cancel: 'Hủy',
  done: 'Xong',
  later: 'Để sau',
  /** The "+n" chip at the end of a row of choices, read out in full. */
  moreChoices: (n: number) => `Xem thêm ${n} lựa chọn`,
  undo: 'Hoàn tác',
  keep: 'Giữ nguyên',
  rewrite: 'Viết lại',
  add: 'Thêm',
  edit: 'Sửa',
  remove: 'Xóa',
  up: 'Lên',
  down: 'Xuống',
  understood: 'Đã hiểu',
  why: 'Vì sao?',
  exportBackup: 'Sao lưu ra tệp',
  importBackup: 'Khôi phục từ tệp',
  identityPrefix: 'Tôi là người',
  minutesUnit: 'phút',
  stepOf: (i: number, n: number) => `Bước ${i} trên ${n}`,
  ratingLabel: {
    '+': 'Có giúp',
    '=': 'Không giúp, cũng không cản',
    '-': 'Đi ngược',
  },
  ratingGlyph: { '+': '+', '=': '=', '-': '−' },
  ratingSpoken: {
    '+': 'có giúp',
    '=': 'không giúp, cũng không cản',
    '-': 'đi ngược',
  },
  schedule: {
    daily: 'Hằng ngày',
    weekdays: 'Ngày làm việc',
    weekends: 'Cuối tuần',
    custom: 'Chọn ngày',
  },
  tabs: { app: 'Thói quen', home: 'Hôm nay', today: 'Cả ngày', identities: 'Bản thân', settings: 'Cài đặt' },
  loadingSlow: 'Đang mở dữ liệu trên máy…',
} as const;

/** Suggestions after "Tôi là người", wherever an identity is first written (O3, W-identity). */
export const identityChips = [
  'đọc sách',
  'giữ sức khỏe',
  'ngủ đủ giấc',
  'viết code cẩn thận',
  'học điều mới mỗi ngày',
  'dành thời gian cho gia đình',
] as const;

/** A statement that reads like a result is questioned once, in the same words everywhere. */
export const outcomeQuestion = {
  outcomeWarning:
    'Câu này giống một kết quả muốn đạt hơn là một kiểu người. Thử viết về việc bạn sẽ làm đều đặn, ví dụ: “Tôi là người vận động mỗi ngày”.',
  keepStatement: 'Giữ câu này',
} as const;
