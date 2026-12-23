// UI strings for the "settings" area. Plain strings, or functions for interpolation.
// Owned by the settings feature; every string must pass src/copy/copy.test.ts.
// "Sao lưu ra tệp", "Khôi phục từ tệp", Hủy live in common.ts; the credit line in about.ts.

export const settings = {
  title: 'Cài đặt',
  /** Above the groups while a downloaded version waits; its button is vi.status.update.reload. */
  updateReady: 'Có bản mới',

  method: {
    heading: 'Phương pháp',
    about: 'Về phương pháp',
    editDay: 'Sửa ngày bình thường',
  },

  look: {
    heading: 'Hiển thị',
    theme: 'Giao diện',
    themeOptions: { system: 'Theo máy', light: 'Sáng', dark: 'Tối' },
    hand: 'Tay cầm máy',
    handOptions: { right: 'Phải', left: 'Trái' },
    handHint: 'Nút ghi lại ở mục Ngày nằm về phía tay này.',
    haptics: 'Rung khi ghi lại',
    sound: 'Âm thanh khi ghi lại',
    skyMotion: 'Cảnh chuyển động',
    skyMotionHint: 'Tranh ở mục Hôm nay và Cả ngày.',
  },

  /** The evening reminder (SPEC §4 T3b): a row in Ngày, and its page. */
  reminder: {
    row: 'Nhắc ghi lại',
    title: 'Nhắc ghi lại',
    time: 'Mỗi tối lúc',
    beforeBed: 'Trước giờ đi ngủ 30 phút',
    calendar: 'Thêm vào Lịch',
    calendarSub: 'Lịch của máy nhắc mỗi ngày',
    changeHint: 'Đổi giờ thì xóa lời nhắc cũ trong Lịch rồi thêm lại.',
    /** iPhone has no Lịch in its share sheet: the file goes through Tệp. */
    openHint: 'Trên iPhone: chọn Lưu vào Tệp, mở tệp trong ứng dụng Tệp rồi chọn Thêm tất cả.',
    made: 'Đã tạo tệp nhắc.',
    /** The calendar event's name and alert. */
    eventTitle: 'Ghi lại hôm nay trong Nếp',
    eventNote: 'Mở Nếp từ màn hình chính.',
    fileName: 'nhac-ghi-lai-nep.ics',
  },

  day: {
    heading: 'Ngày',
    start: 'Ngày mới bắt đầu lúc',
    startHint: 'Việc làm sau nửa đêm nhưng trước giờ này vẫn tính cho hôm trước.',
  },

  data: {
    heading: 'Dữ liệu',
    /** Under "Sao lưu ra tệp": why a backup matters. */
    note: 'Dữ liệu chỉ nằm trên máy này',
    lastBackup: (when: string) => `Lần sao lưu gần nhất: ${when}`,
    lastBackupNever: 'chưa có',
    lastBackupToday: 'hôm nay',
    lastBackupDaysAgo: (n: number) => `${n} ngày trước`,
    /** The file is plain JSON that anyone holding it can read; the toast says so, rather than a longer
     *  row note. */
    backupDone: 'Đã tạo tệp sao lưu. Tệp không có mật khẩu.',
    /** In the demo: a backup holds the real data, never the sample. */
    demoNote: 'Bạn đang xem dữ liệu mẫu. Tệp sao lưu tạo từ đây vẫn chứa dữ liệu thật của bạn, không có dữ liệu mẫu.',
    backupDoneDemo: 'Đã tạo tệp sao lưu dữ liệu thật của bạn. Tệp không có mật khẩu.',
    backupFailed: 'Chưa tạo được tệp sao lưu. Hãy thử lại.',
    iosTitle: 'Dùng Nếp từ màn hình chính',
    iosBody:
      'Dữ liệu trong Safari không tự chuyển sang Nếp ở màn hình chính. Hãy sao lưu ra tệp ở đây, thêm Nếp vào màn hình chính, rồi mở Nếp từ đó và chọn Khôi phục từ tệp.',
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
    enter: 'Xem thử dữ liệu mẫu',
    /** Outside the demo, the description of "Xem thử với dữ liệu mẫu". */
    note: 'Dữ liệu thật của bạn được giữ riêng và không thay đổi khi bạn xem dữ liệu mẫu.',
    exit: 'Thoát dữ liệu mẫu',
    failed: 'Chưa mở được dữ liệu mẫu. Hãy thử lại.',
  },

  wipe: {
    open: 'Xóa toàn bộ dữ liệu',
    title: 'Xóa toàn bộ dữ liệu trên máy này?',
    body: 'Mọi việc, thói quen và các lần đã ghi trên máy này sẽ bị xóa. Trang Thói quen sẽ mở lại từ bước đầu tiên. Muốn giữ lại thì hãy sao lưu ra tệp trước.',
    /** Inside the demo, where the user may read "mọi việc" as the sample only. */
    bodyDemo: 'Dữ liệu thật của bạn và dữ liệu mẫu trên máy này đều sẽ bị xóa. Trang Thói quen sẽ mở lại từ bước đầu tiên. Muốn giữ lại thì hãy sao lưu ra tệp trước.',
    confirm: 'Xóa toàn bộ',
    failed: 'Chưa xóa được dữ liệu. Hãy thử lại.',
  },

  import: {
    title: 'Khôi phục từ tệp',
    body: 'Chọn tệp sao lưu mà Dev Buddy đã tạo. Tên tệp bắt đầu bằng “nep-sao-luu”.',
    choose: 'Chọn tệp',
    chooseOther: 'Chọn tệp khác',
    invalid: 'Dev Buddy không đọc được tệp này. Hãy chọn tệp sao lưu có tên bắt đầu bằng “nep-sao-luu”.',
    newer: 'Tệp này được tạo từ một bản Dev Buddy mới hơn bản bạn đang dùng. Hãy cập nhật Dev Buddy rồi thử lại.',
    /** `date` is dd/MM/yyyy. */
    preview: (date: string, entries: number, habits: number, done: number) =>
      `Bản sao lưu ngày ${date}: ${entries} việc trong ngày, ${habits} thói quen, ${done} lần đã làm.`,
    replaceNote:
      'Dữ liệu đang có trên máy này sẽ bị thay bằng dữ liệu trong tệp. Muốn giữ dữ liệu hiện tại, hãy sao lưu ra tệp trước.',
    /** From the demo: the restore lands in the real data and leaves the demo. */
    replaceNoteDemo:
      'Dữ liệu thật của bạn trên máy này sẽ bị thay bằng dữ liệu trong tệp. Trang Thói quen cũng sẽ thoát dữ liệu mẫu.',
    confirm: 'Khôi phục',
    done: 'Đã khôi phục dữ liệu.',
    failed: 'Chưa khôi phục được. Hãy thử lại.',
  },
} as const;
