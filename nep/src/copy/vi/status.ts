// UI strings for the "status" area: full-screen states (SPEC §4 "Full-screen states"), the error
// boundary, the update toast and the save/storage feedback owned by the platform layer.
// Every string must pass src/copy/copy.test.ts.
export const status = {
  recovery: {
    title: 'Không đọc được dữ liệu đã lưu',
    body: 'Dev Buddy chưa mở được dữ liệu đã lưu, nhưng dữ liệu đó vẫn còn trên máy. Bạn có thể tải dữ liệu gốc này về để cất giữ, rồi khôi phục từ một tệp sao lưu hoặc bắt đầu lại.',
    downloadRaw: 'Tải dữ liệu gốc',
    importBackup: 'Khôi phục từ tệp',
    startFresh: 'Bắt đầu lại',
    /** Shown when the raw value cannot be read back at all. */
    nothingToDownload: 'Không còn dữ liệu gốc nào để tải về.',
    /** Offered when storage could not be read at all (nothing stored was found to be broken). */
    retry: 'Thử lại',
    retryFailed: 'Vẫn chưa đọc được dữ liệu đã lưu. Bạn có thể thử lại sau ít phút.',
    /** "Bắt đầu lại" refused: the stored value could not be read or its copy could not be kept. */
    startFreshFailed: 'Chưa bắt đầu lại được. Dữ liệu gốc vẫn được giữ nguyên.',
    /** Asked before "Bắt đầu lại" replaces the stored value; confirmed with startFresh's own label. */
    startOver: {
      title: 'Bắt đầu lại từ đầu?',
      body: 'Dữ liệu chưa đọc được sẽ không mở được trong Dev Buddy nữa. Muốn giữ thì hãy tải dữ liệu gốc về trước.',
    },
  },
  /** The recovery screen restores a backup in place: the import route is not reachable from it. */
  restore: {
    invalid: 'Dev Buddy không đọc được tệp này. Hãy chọn tệp sao lưu có tên bắt đầu bằng “nep-sao-luu”.',
    newer: 'Tệp này được tạo từ một bản Dev Buddy mới hơn bản bạn đang dùng. Hãy cập nhật Dev Buddy rồi thử lại.',
    chooseOther: 'Chọn tệp khác',
    preview: (date: string, entries: number, habits: number, done: number) =>
      `Bản sao lưu ngày ${date}: ${entries} việc trong ngày, ${habits} thói quen, ${done} lần đã làm.`,
    confirm: 'Khôi phục',
    cancel: 'Hủy',
    done: 'Đã khôi phục dữ liệu.',
    failed: 'Chưa khôi phục được. Hãy thử lại.',
  },
  readOnly: {
    title: 'Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục.',
    /** The title instead when another window moved this one's data to the browser's main store. */
    moved: 'Dữ liệu đã được chuyển sang chỗ lưu chính. Tải lại để tiếp tục.',
    reload: 'Tải lại',
  },
  update: {
    text: 'Đã có bản cập nhật.',
    reload: 'Tải lại',
  },
  errorBoundary: {
    title: 'Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng.',
    backToToday: 'Về mục Ngày',
    downloadRaw: 'Tải dữ liệu gốc',
    /** Where Xóa toàn bộ and Khôi phục từ tệp stay reachable when stored data breaks Ngày itself. */
    openSettings: 'Mở Cài đặt',
  },
  /** Filename stems; the date is appended as YYYY-MM-DD. */
  files: {
    backup: 'nep-sao-luu',
    raw: 'nep-du-lieu-goc',
  },
} as const;
