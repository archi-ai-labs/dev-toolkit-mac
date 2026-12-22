import { placePhrase } from '../sentences';

// UI strings for the "today" area. Plain strings, or functions for interpolation.
// Owned by the today feature; every string must pass src/copy/copy.test.ts.
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const today = {
  title: 'Ngày của bạn',
  /** The column beside the timeline. */
  sideLabel: 'Hôm nay',
  /** On the sky: today's habits done out of those due. */
  doneOf: (done: number, all: number) => `${done}/${all} đã làm`,

  // ----- waiting tray above the timeline (SPEC §4 T1, in display order) -----
  storageMemory: 'Dữ liệu hiện chỉ được giữ trong lúc ứng dụng còn mở. Hãy sao lưu ra tệp trước khi đóng.',
  storageSaveError: 'Chưa lưu được thay đổi gần nhất. Hãy sao lưu ra tệp để giữ dữ liệu.',
  /** storageKind 'localstorage': the browser's main store did not open, so this session saves to a
   *  fallback that a later launch may not read. */
  storageLocal:
    'Trình duyệt chưa lưu dữ liệu được như bình thường nên lần mở sau có thể không còn những gì bạn ghi lúc này. Hãy sao lưu ra tệp để giữ dữ liệu.',
  /** Appended to a storage warning inside the demo: "Sao lưu ra tệp" there saves the real data. */
  storageDemoHint: 'Tệp sao lưu tạo từ đây chứa dữ liệu thật của bạn, không có dữ liệu mẫu.',
  exportBackup: 'Sao lưu ra tệp',
  exportDone: 'Đã tạo tệp sao lưu. Tệp không có mật khẩu.',
  exportDoneDemo: 'Đã tạo tệp sao lưu dữ liệu thật của bạn. Tệp không có mật khẩu.',
  exportFailed: 'Chưa tạo được tệp sao lưu. Hãy thử lại.',
  demoBanner: 'Dữ liệu mẫu',
  demoExitShort: 'Thoát',
  /** The name "Thoát" is read with. */
  demoExit: 'Thoát dữ liệu mẫu',
  /** The draft card's name when nothing is typed yet; otherwise the typed two-minute or behavior. */
  draftNameFallback: 'Thói quen mới',
  draftShort: 'Đang thêm dở',
  /** Read before the draft card's name ("Làm tiếp: Thói quen mới, Đang thêm dở"), not shown. */
  draftContinue: 'Làm tiếp',
  draftDiscard: 'Bỏ nháp',
  draftDiscardTitle: 'Bỏ thói quen đang thêm dở?',
  draftDiscardConfirm: 'Bỏ',
  draftDiscardKeep: 'Giữ',
  /** Over a day with no habit yet, when some rows carry anchorMark. */
  emptyText: 'Bấm + để thêm thói quen đầu tiên.',
  /** The same day when no entry suits a first habit, so no row is marked. It points at addHabit at the
   *  foot: most entries are then rated '−', and their sheet offers to cut down, not to add after them. */
  emptyTextNoMarks: 'Bấm “Thêm thói quen mới” để bắt đầu.',

  // ----- backfill block (Flow C step 2); the word is always "chưa ghi" -----
  /** The full sentence: a row of R1's list, and the name of the answers on Ngày's card. */
  backfillYesterday: (level: string) => `Hôm qua chưa ghi: ${level}`,
  backfillOn: (day: string, level: string) => `${day} chưa ghi: ${level}`,
  /** The top line of Ngày's card, over the habit's name. */
  backfillYesterdayShort: 'Hôm qua chưa ghi',
  backfillDayShort: (day: string) => `${day} chưa ghi`,
  /** How the yellow count on Ngày's card is read. */
  backfillLeft: (n: number) => `Còn ${n} lần chưa ghi`,
  backfillDone: 'Đã làm',
  backfillSkipped: 'Nghỉ',
  backfillMissed: 'Không làm',
  /** R1 only: Ngày's card shows one at a time. */
  backfillMore: (n: number) => `Xem thêm ${n} lần chưa ghi`,
  backfillLater: 'Để sau',
  // ----- away card (SPEC §4 T1 "Away"): silent days become paused days in one answer -----
  awayTitle: (n: number) => `Vắng ${n} ngày`,
  awayRange: (from: string, last: string) => `${from} đến ${last} chưa ghi gì`,
  awayYes: 'Tôi đi vắng',
  awayOneByOne: 'Ghi từng ngày',
  awayDone: (n: number) => `Đã tạm dừng ${n} ngày vắng`,
  // ----- reminder card (SPEC §4 T1 "Reminder card"): asked once -----
  reminderAskTitle: 'Nhắc ghi lại mỗi tối?',
  reminderAskWhen: (time: string, beforeBed: boolean) => (beforeBed ? `${time}, trước giờ đi ngủ 30 phút` : time),
  reminderAskYes: 'Đặt giờ nhắc',
  reminderAskNo: 'Không cần',

  // ----- timeline items -----
  /** Over the label of the two bookends, which the timeline draws larger. */
  bookendTag: { wake: 'Bắt đầu ngày', sleep: 'Kết thúc ngày' },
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
  /** The pill on the entries suggested for a first habit (spreadFirstHabitAnchors), and its name. */
  anchorMark: '+ Thói quen',
  anchorMarkName: (label: string) => `Thêm thói quen sau “${label}”`,
  sleepBand: (duration: string) => `Ngủ ${duration}`,

  // ----- habit row (height budget: label + lines A, B, C) -----
  placeLine: (location: string) => `ở ${placePhrase(location)}.`,
  bundleLocked: (location: string, wanted: string) => `ở ${placePhrase(location)}. Sau đó được: ${wanted}`,
  bundleLockedNoPlace: (wanted: string) => `Sau đó được: ${wanted}`,
  bundleUnlocked: (wanted: string) => `Giờ bạn được: ${wanted}`,
  newMarker: 'mới',
  /** After the seven dots of this week on a habit row: every time it was done, never reset. */
  tallyCount: (n: number) => `${n} lần`,
  /** How the seven dots read. */
  weekLabel: (days: number, total: number) =>
    `${days > 0 ? `Tuần này đã làm ${days} ngày` : 'Tuần này chưa làm'}, tổng cộng ${total} lần`,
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
    notScheduled: 'hôm nay không có lịch, chạm để ghi thêm một lần',
    beforeStart: 'chưa đến ngày bắt đầu, chạm để ghi thêm một lần',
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

  // ----- T1a entry sheet -----
  entry: {
    /** The items of the main page, each a page of the sheet (SPEC §4 T1a). */
    pages: { 'bieu-tuong': 'Biểu tượng', gio: 'Giờ, nơi, lịch', ten: 'Tên và ghi chú', 'thu-tu': 'Thứ tự trong ngày' },
    /** Biểu tượng reached by a link on a bookend (the rest of the page's copy is in vi.icons). */
    iconFixed: { wake: 'Việc này luôn có mặt trời mọc.', sleep: 'Việc này luôn có mặt trăng.' },
    backTo: (label: string) => `Quay lại ${label}`,
    /** "06:50, ở bếp, hằng ngày": the time and the place when set, then how often. The caller passes the
     *  schedule as it reads mid-sentence. */
    when: (schedule: string, time?: string, location?: string) =>
      `${time ? `${time}, ` : ''}${location ? `ở ${placePhrase(location)}, ` : ''}${schedule}`,
    orderSub: 'Lên, xuống',
    orderBetween: (prev: string, next: string) => `Đang ở giữa “${prev}” và “${next}”.`,
    orderAfter: (prev: string) => `Đang ở sau “${prev}”.`,
    orderBefore: (next: string) => `Đang ở trước “${next}”.`,
    orderFixed: { wake: 'Việc này luôn ở đầu ngày.', sleep: 'Việc này luôn ở cuối ngày.' },
    ratingAsk: 'Việc này giúp hay cản bạn?',
    /** On the three rating tiles, short enough to sit side by side on a 320px screen. */
    ratingShort: { '+': 'Có giúp', '=': 'Bình thường', '-': 'Đi ngược' },
    removeSub: 'Có thể hoàn tác ngay sau đó',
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
    ratingNote: 'Vì sao việc này giúp hay cản bạn?',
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
