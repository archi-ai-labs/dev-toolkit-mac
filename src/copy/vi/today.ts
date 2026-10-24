import { placePhrase } from '../sentences';

// UI strings for the "today" area. Plain strings, or functions for interpolation.
// Owned by the today feature; every string must pass src/copy/copy.test.ts.
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const today = {
  title: 'Ngày của bạn',

  // ----- blocks above the timeline (SPEC §4 T1, in display order) -----
  storageMemory: 'Dữ liệu hiện chỉ được giữ trong lúc ứng dụng còn mở. Hãy sao lưu ra tệp trước khi đóng.',
  storageSaveError: 'Chưa lưu được thay đổi gần nhất. Hãy sao lưu ra tệp để giữ dữ liệu.',
  /** storageKind 'localstorage': the browser's main store did not open, so this session saves to a
   *  fallback that a later launch may not read. */
  storageLocal:
    'Trình duyệt chưa lưu dữ liệu được như bình thường nên lần mở sau có thể không còn những gì bạn ghi lúc này. Hãy sao lưu ra tệp để giữ dữ liệu.',
  /** Appended to a storage warning inside the demo: "Sao lưu ra tệp" there saves the real data. */
  storageDemoHint: 'Tệp sao lưu tạo từ đây chứa dữ liệu thật của bạn, không có dữ liệu mẫu.',
  exportBackup: 'Sao lưu ra tệp',
  exportDone: 'Đã tạo tệp sao lưu.',
  exportDoneDemo: 'Đã tạo tệp sao lưu dữ liệu thật của bạn.',
  exportFailed: 'Chưa tạo được tệp sao lưu. Hãy thử lại.',
  demoBanner: 'Bạn đang xem dữ liệu mẫu.',
  demoExit: 'Thoát dữ liệu mẫu',
  draftResume: (what: string) => `Bạn đang thêm dở: ${what}`,
  draftFallback: 'một thói quen mới',
  draftContinue: 'Làm tiếp',
  draftDiscard: 'Bỏ nháp',
  draftDiscardTitle: 'Bỏ thói quen đang thêm dở?',
  draftDiscardConfirm: 'Bỏ',
  draftDiscardKeep: 'Giữ',
  emptyText:
    'Chưa có thói quen mới nào. Chạm vào một việc bạn làm mỗi ngày, rồi chọn “Thêm thói quen sau việc này”.',
  emptySuggest: 'Xem gợi ý',
  suggestTitle: 'Gắn một thói quen nhỏ vào ngày của bạn',
  suggestLead: 'Chọn một việc bạn vẫn làm mỗi ngày. Bạn sẽ làm thói quen mới ngay sau việc đó.',

  // ----- backfill block (Flow C step 2); the word is always "chưa ghi" -----
  backfillYesterday: (level: string) => `Hôm qua chưa ghi: ${level}`,
  backfillOn: (day: string, level: string) => `${day} chưa ghi: ${level}`,
  backfillDone: 'Đã làm',
  backfillSkipped: 'Nghỉ có lý do',
  backfillMissed: 'Không làm',
  backfillMore: (n: number) => `Xem thêm ${n} lần chưa ghi`,
  backfillLater: 'Để sau',

  // ----- timeline items -----
  /** "06:50, Đánh răng, đánh giá: có giúp" (+ ", hôm nay không có"). Time and rating are optional.
   *  `planState` (vi.breakPlan.row.entryActive) ends the name of an entry with a live break plan. */
  entryName: (
    time: string | undefined,
    label: string,
    ratingSpoken: string | undefined,
    scheduledToday: boolean,
    planState?: string,
  ) =>
    [
      time,
      label,
      ratingSpoken ? `đánh giá: ${ratingSpoken}` : undefined,
      scheduledToday ? undefined : 'hôm nay không có',
      planState,
    ]
      .filter((s): s is string => Boolean(s))
      .join(', '),
  prepLine: (text: string) => `Chuẩn bị: ${text}`,
  nowLine: (time: string) => `Bây giờ ${time}`,
  collapsed: (n: number) => `${n} việc khác`,
  sleepBand: (duration: string) => `Ngủ, ${duration}`,

  // ----- habit row (height budget: label + lines A, B, C) -----
  placeLine: (location: string) => `ở ${placePhrase(location)}.`,
  bundleLocked: (location: string, wanted: string) => `ở ${placePhrase(location)}. Sau đó được: ${wanted}`,
  bundleLockedNoPlace: (wanted: string) => `Sau đó được: ${wanted}`,
  bundleUnlocked: (wanted: string) => `Giờ bạn được: ${wanted}`,
  newMarker: 'mới',
  tallyCount: (n: number) => `${n} phiếu`,
  tallyLabel: (total: number, statement: string, windowCount: number) =>
    `${total} phiếu cho người ${statement}, ${windowCount} phiếu trong 4 tuần gần đây`,
  missedOnceYesterday: 'Hôm qua lỡ, chuyện bình thường. Hôm nay chỉ cần làm như mọi lần.',
  missedOnceEarlier: 'Lần trước lỡ, chuyện bình thường. Hôm nay chỉ cần làm như mọi lần.',
  taskLine: (text: string) => `Chuẩn bị một lần: ${text}`,
  taskDone: 'Đã xong một việc chuẩn bị. Từ giờ, bắt đầu thói quen này sẽ dễ hơn.',
  checkLabel: (action: string) => `Đã làm: ${action}`,
  /** Spoken with the check control (its description), because the drawn shape is the only other cue. */
  checkState: {
    pending: 'chưa làm hôm nay',
    pendingAfterMiss: 'chưa làm hôm nay, lần trước đã lỡ',
    done: 'đã ghi hôm nay, chạm lần nữa để bỏ đánh dấu',
    skipped: 'hôm nay đã nghỉ',
    notScheduled: 'hôm nay không có lịch, chạm để ghi thêm một phiếu',
    beforeStart: 'chưa đến ngày bắt đầu, chạm để ghi thêm một phiếu',
    paused: 'đang tạm dừng, chạm để mở chi tiết',
  },

  // ----- check-off toasts -----
  logged: (action: string) => `Đã ghi: ${action}`,
  doMore: 'Đã làm nhiều hơn',
  doMoreDone: 'Đã ghi là làm nhiều hơn. Lần sau vẫn chỉ cần làm như cũ.',
  unchecked: 'Đã bỏ đánh dấu',

  // ----- foot of the screen -----
  addHabit: 'Thêm thói quen mới',
  backupReminder: (when: string) => `Dữ liệu chỉ nằm trên máy này. Lần sao lưu gần nhất: ${when}.`,
  backupNever: 'chưa có',
  backupLater: 'Để sau',
  jumpPill: (name: string, n: number) => `Còn ${n} thói quen. Tiếp theo: ${name}`,

  // ----- T1a entry sheet -----
  entry: {
    addHabit: '+ Thêm thói quen sau việc này',
    rateFirst: 'Đánh giá từng việc trước khi thêm thói quen',
    labelField: 'Tên việc',
    eventSwitch: 'Việc này tự xảy ra',
    eventHint: 'Ví dụ: chuông báo thức reo, hết giờ làm.',
    timeField: 'Khoảng mấy giờ',
    durationField: 'Kéo dài khoảng',
    durationUnit: 'phút',
    locationField: 'Ở đâu',
    scheduleField: 'Diễn ra',
    ratingField: 'Đánh giá',
    ratingNote: 'Vì sao?',
    rushedSwitch: 'Lúc này thường vội',
    orderGroup: 'Thứ tự trong ngày',
    up: 'Lên',
    down: 'Xuống',
    remove: 'Xóa việc này',
    removed: (label: string) => `Đã xóa “${label}”`,
    whyLink: 'Vì sao cần ghi lại ngày?',
    outOfOrder: (time: string, aboveTime: string) => `Việc lúc ${time} đang nằm sau việc lúc ${aboveTime}. Chuyển lên cho đúng giờ?`,
    outOfOrderMove: 'Chuyển',
    outOfOrderKeep: 'Giữ nguyên',
    /** The time is earlier than the wake bookend, which nothing can be placed above. */
    beforeWake: (time: string, wake: string, wakeTime: string) =>
      `Việc lúc ${time} sớm hơn “${wake}” (${wakeTime}). Đổi giờ “${wake}” thành ${time}?`,
    beforeWakeMove: 'Đổi giờ',
  },

  // ----- delete with dependents -----
  reanchor: {
    title: (n: number, label: string) =>
      `Có ${n} thói quen đang gắn sau “${label}”. Chuyển sang gắn sau việc nào?`,
    listLabel: 'Gắn sau việc',
    other: 'Chọn việc khác',
    confirm: 'Chuyển và xóa',
    cancel: 'Hủy',
  },
} as const;
