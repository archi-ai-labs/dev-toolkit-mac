// UI strings for the "settings" area. Plain strings, or functions for interpolation.
// Owned by the settings feature; every string must pass src/copy/copy.test.ts.
// "Sao lưu ra tệp", "Khôi phục từ tệp", Hủy live in common.ts; the credit line in about.ts.

export const settings = {
  title: 'Cài đặt',

  method: {
    heading: 'Phương pháp',
    about: 'Về phương pháp',
    editDay: 'Sửa ngày bình thường',
  },

  look: {
    heading: 'Giao diện',
    theme: 'Giao diện',
    themeOptions: { system: 'Theo máy', light: 'Sáng', dark: 'Tối' },
    hand: 'Tay cầm máy',
    handOptions: { right: 'Tay phải', left: 'Tay trái' },
    handHint: 'Đổi bên của nút ghi lại trên các dòng thói quen và các việc đang bớt.',
    haptics: 'Rung khi ghi lại',
  },

  day: {
    heading: 'Ngày',
    start: 'Ngày mới bắt đầu lúc',
    startHint: 'Việc làm sau nửa đêm nhưng trước giờ này vẫn tính cho hôm trước.',
  },

  data: {
    heading: 'Dữ liệu',
    note: 'Dữ liệu chỉ nằm trên máy này. Dùng sao lưu để chuyển sang máy khác.',
    lastBackup: (when: string) => `Lần sao lưu gần nhất: ${when}`,
    lastBackupNever: 'chưa có',
    lastBackupToday: 'hôm nay',
    lastBackupDaysAgo: (n: number) => `${n} ngày trước`,
    backupDone: 'Đã tạo tệp sao lưu.',
    /** In the demo: a backup holds the real data, never the sample. */
    demoNote: 'Bạn đang xem dữ liệu mẫu. Tệp sao lưu tạo từ đây vẫn chứa dữ liệu thật của bạn, không có dữ liệu mẫu.',
    backupDoneDemo: 'Đã tạo tệp sao lưu dữ liệu thật của bạn.',
    backupFailed: 'Chưa tạo được tệp sao lưu. Hãy thử lại.',
    iosTitle: 'Dùng Nếp từ màn hình chính',
    iosBody:
      'Thêm Nếp vào màn hình chính rồi khôi phục từ tệp sao lưu ở đó. Dữ liệu trong Safari không tự chuyển sang.',
    installTitle: 'Thêm vào màn hình chính',
    /** The O1 steps; rendered as an ordered list, so the numbers come from the list. */
    iosSteps: [
      'Chạm nút Chia sẻ ở thanh dưới của Safari.',
      'Chọn “Thêm vào Màn hình chính”.',
      'Mở Nếp từ màn hình chính.',
    ],
    androidStep: 'Mở menu trình duyệt, chọn “Cài đặt ứng dụng” hoặc “Thêm vào màn hình chính”.',
  },

  demo: {
    heading: 'Dữ liệu mẫu',
    enter: 'Xem thử với dữ liệu mẫu',
    exit: 'Thoát dữ liệu mẫu',
    failed: 'Chưa mở được dữ liệu mẫu. Hãy thử lại.',
  },

  wipe: {
    heading: 'Xóa toàn bộ dữ liệu',
    open: 'Xóa toàn bộ',
    title: 'Xóa toàn bộ dữ liệu trên máy này?',
    body: 'Một bản sao được giữ lại trên máy trong trường hợp bạn đổi ý, nhưng hãy sao lưu ra tệp trước nếu cần.',
    confirm: 'Xóa toàn bộ',
    failed: 'Chưa xóa được dữ liệu. Hãy thử lại.',
  },

  import: {
    title: 'Khôi phục từ tệp',
    body: 'Chọn tệp sao lưu .json đã tạo từ Nếp.',
    choose: 'Chọn tệp',
    chooseOther: 'Chọn tệp khác',
    invalid: 'Tệp này không phải bản sao lưu hợp lệ.',
    newer: 'Bản sao lưu này được tạo bởi phiên bản mới hơn. Hãy cập nhật ứng dụng rồi thử lại.',
    /** `date` is dd/MM/yyyy. */
    preview: (date: string, entries: number, habits: number, done: number) =>
      `Bản sao lưu ngày ${date}: ${entries} việc trong ngày, ${habits} thói quen, ${done} lần đã làm.`,
    replaceNote:
      'Dữ liệu hiện tại trên máy sẽ được thay thế. Một bản sao của dữ liệu hiện tại được giữ lại trên máy.',
    /** From the demo: the restore lands in the real data and leaves the demo. */
    replaceNoteDemo:
      'Dữ liệu thật trên máy sẽ được thay thế, và bạn rời dữ liệu mẫu. Một bản sao của dữ liệu thật được giữ lại trên máy.',
    confirm: 'Khôi phục',
    done: 'Đã khôi phục dữ liệu.',
    failed: 'Chưa khôi phục được. Hãy thử lại.',
  },
} as const;
