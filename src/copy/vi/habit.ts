import { lowerFirst, placePhrase } from '../sentences';

// UI strings for the "habit" area. Plain strings, or functions for interpolation.
// Owned by the habit feature; every string must pass src/copy/copy.test.ts.
// SPEC §4 T1b (habit sheet), T1c (edit habit) and the amber missed-twice block (T1, Flow C).
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const habit = {
  // ----- T1b: the main page of the sheet, and the way back from its pages -----
  sheet: {
    /** The back button above a page's title shows the habit; its name says where it goes. */
    backTo: (title: string) => `Quay lại ${title}`,
    pages: {
      'tien-do': 'Tiến độ',
      muc: 'Cường độ',
      meo: 'Mẹo cho dễ làm',
      'bieu-tuong': 'Biểu tượng',
      chinh: 'Chỉnh thói quen',
    },
    /** One short line under each item of the main page, so it says what is inside before a tap. */
    status: {
      reps: (n: number) => (n > 0 ? `Đã làm ${n} lần` : 'Chưa làm lần nào'),
      later: (behavior: string) => `Khi đã quen: ${behavior}`,
      upgrade: 'Gợi ý: tăng cường độ',
      shrink: 'Gợi ý: giảm cường độ',
      cue: 'Gợi ý: gắn sau việc khác',
      /** While a tip is unused. No number: no study measured the tips together. */
      tipsMore: 'Thêm mẹo giúp tăng khả năng hình thành thói quen',
      tipsTasks: (n: number) => `Còn ${n} việc chuẩn bị`,
      tipsAll: 'Đang dùng đủ 5 mẹo',
      /** Read with the yellow count on Mẹo cho dễ làm: its unused tips. */
      tipsPending: (n: number) => `Còn ${n} mẹo chưa áp dụng`,
      manage: 'Lịch, tạm dừng, thôi',
      manageIssue: 'Có một điều nên xem lại',
    },
  },

  // ----- T1b: Tiến độ, the count and the week -----
  progress: {
    /** Under the big number. */
    unit: 'lần',
    countLabel: (n: number) => (n > 0 ? `Đã làm ${n} lần` : 'Chưa làm lần nào'),
    thisWeek: 'Tuần này',
    /** Under today's mark, in place of its weekday. */
    today: 'Nay',
    earlier: 'Các tuần trước',
    /** "13/10 – 19/10" over an earlier week. */
    weekRange: (from: string, to: string) => `${from} – ${to}`,
  },

  // ----- T1b: Hôm nay -----
  today: {
    heading: 'Hôm nay',
    markDone: 'Đã làm',
    rest: 'Hôm nay nghỉ',
    restReasons: {
      sick: 'Ốm',
      rest: 'Nghỉ có chủ đích',
      travel: 'Đi xa',
      other: 'Lý do khác',
    },
    /** The same reasons inside a sentence ("Hôm nay nghỉ: ốm."). */
    restReasonsSpoken: {
      sick: 'ốm',
      rest: 'nghỉ có chủ đích',
      travel: 'đi xa',
      other: 'lý do khác',
    },
    restLogged: 'Đã ghi: nghỉ hôm nay. Không tính là lỡ.',
    logged: (action: string) => `Đã ghi: ${action}`,
    done: 'Đã làm hôm nay.',
    doMore: 'Hôm nay làm nhiều hơn',
    doMoreDone: 'Đã ghi là làm nhiều hơn. Lần sau vẫn chỉ cần làm như cũ.',
    unmark: 'Bỏ đánh dấu',
    unmarked: 'Đã bỏ đánh dấu',
    skipped: (reason: string) => `Hôm nay nghỉ: ${reason}.`,
    unskip: 'Bỏ ghi nghỉ',
    pending: 'Chưa làm',
    notScheduled: 'Hôm nay không có lịch, nhưng làm vẫn được tính.',
    beforeStart: (day: string) => `Bắt đầu từ ${day}, nhưng làm trước vẫn được tính.`,
    tomorrow: 'ngày mai',
    paused: (since: string) => `Đang tạm dừng từ ${since}.`,
    sinceToday: 'hôm nay',
    resume: 'Tiếp tục',
  },

  // ----- T1b: the day marks of Tiến độ -----
  calendar: {
    /** "Thứ Ba 21/10: đã làm". */
    cell: (day: string, word: string) => `${day}: ${word}`,
    cellToday: (day: string, word: string) => `${day}, hôm nay: ${word}`,
    words: {
      done: 'đã làm',
      more: 'làm nhiều hơn',
      missed: 'lỡ',
      unconfirmed: 'chưa ghi',
      skipped: 'nghỉ',
      notScheduled: 'không có lịch',
      paused: 'tạm dừng',
      future: 'chưa tới',
    },
    /** Three marks, one word each, under the week. */
    legendName: 'Các dấu trên lịch',
    legend: {
      done: 'đã làm',
      missed: 'lỡ',
      skipped: 'nghỉ',
      paused: 'tạm dừng',
    },
    menu: {
      done: 'Đã làm',
      skipped: 'Nghỉ có lý do',
      missed: 'Lỡ',
      clear: 'Chưa ghi',
    },
  },

  // ----- T1b: Cường độ (shrink, upgrade) -----
  level: {
    now: 'Bây giờ',
    later: 'Khi đã quen',
    shrink: 'Giảm cường độ',
    shrinkTitle: 'Nhẹ hơn nữa thì bạn sẽ làm gì?',
    shrinkPlaceholder: 'Ví dụ: chỉ lấy sách ra khỏi giá',
    shrinkMissing: 'Viết một bước nhỏ hơn.',
    shrinkDone: 'Đã giảm cường độ. Từ hôm nay, làm như vậy là đủ.',
    upgradeLine: (done: number, window: number) =>
      `Bạn đã làm ${done} trong ${window} lần gần nhất, hơn 3 tuần rồi. Thấy nhẹ thì tăng một chút.`,
    upgrade: 'Tăng cường độ',
    upgradeTitle: 'Từ nay mỗi lần bạn sẽ làm gì?',
    upgradeNote: 'Chỉ nên tăng một chút. Lúc nào thấy nặng, bạn có thể giảm lại ngay.',
    upgradeMissing: 'Viết việc bạn sẽ làm mỗi lần.',
  },

  // ----- v1.2: Goldilocks feel rating (SPEC §14.4 T1, T1b; §14.7) -----
  // The cue buttons reuse level.shrink and the existing 'Gắn sau việc khác' (missedTwice.reanchor).
  feel: {
    /** Group name of the three choices in Hôm nay. */
    ask: 'Hôm nay bạn thấy cường độ này thế nào?',
    /** Group name of the toast's choices: Ngày says "việc này", as the toast line does. */
    askToast: 'Hôm nay bạn thấy việc này nhẹ hay nặng?',
    toast: (action: string) => `Đã ghi: ${action}. Hôm nay bạn thấy việc này nhẹ hay nặng?`,
    toastMore: 'Đã ghi là làm nhiều hơn. Hôm nay bạn thấy việc này nhẹ hay nặng?',
    options: { light: 'Nhẹ quá', right: 'Vừa sức', heavy: 'Nặng quá' },
    spoken: { light: 'nhẹ quá', right: 'vừa sức', heavy: 'nặng quá' },
    reveal: 'Ghi cảm giác về cường độ này',
    why: 'Vì sao hỏi điều này?',
    /** `counts` is copy/reviewLines.recentFeelsText(recent). */
    recent: (counts: string) => `Gần đây bạn thấy cường độ này ${counts}.`,
    count: (feel: string, n: number) => `${feel} ${n} lần`,
    adviceLight: (done: number, window: number) =>
      `Hai lần gần đây bạn thấy nhẹ quá, và đã làm ${done} trong ${window} lần gần nhất. Muốn thì tăng một chút, giữ nguyên cũng tốt.`,
    adviceLightStart: (done: number, window: number) =>
      `Bản 2 phút nhẹ là để dễ bắt đầu. Bạn đã làm ${done} trong ${window} lần gần nhất, muốn thì tăng một chút.`,
    adviceHeavy: 'Lần gần nhất bạn thấy nặng quá. Bước nhỏ hơn vẫn tính là đã làm.',
    adviceCue: 'Cường độ này đã nhẹ mà vẫn có hôm lỡ. Có thể việc ngay trước chưa đủ để nhắc bạn bắt đầu.',
  },

  // ----- T1b: the cue under the title, and what may keep it from working (on Chỉnh thói quen) -----
  loop: {
    /** "Sau khi pha cà phê, ở bàn ăn". The Dễ thấy setup is not spliced in: it is an instruction
     *  ("Đặt sách lên bàn ăn từ tối hôm trước"), shown in its own row under Mẹo cho dễ làm. */
    cueText: (lead: string, location: string) => `${lead}, ở ${placePhrase(location)}`,
    /** A habit whose anchor no longer resolves: only the place is known. */
    cuePlaceOnly: (location: string) => `Ở ${placePhrase(location)}`,
    frequencyGap: (days: string) =>
      `Việc ngay trước thói quen này không có vào ${days} nên những ngày đó không có gì nhắc bạn bắt đầu.`,
    /** `label` is the paused anchor habit's current level, so the reader knows which one to resume. */
    anchorPaused: (label: string) => `“${label}” đang tạm dừng nên chưa có gì nhắc bạn bắt đầu thói quen này.`,
    locationDiffers: (habitLocation: string, anchorLocation: string) =>
      `Thói quen ở ${placePhrase(habitLocation)}, còn việc ngay trước ở ${placePhrase(anchorLocation)}. Làm cùng một chỗ thường dễ nhớ hơn.`,
    moveTo: (location: string) => `Đổi về ${placePhrase(location)}`,
  },

  // ----- T1b: Mẹo cho dễ làm (the four laws and the motive) and the one-time tasks -----
  levers: {
    obvious: 'Dễ thấy',
    attractive: 'Hấp dẫn',
    easy: 'Dễ làm',
    satisfying: 'Thỏa mãn',
    motive: 'Lý do của bạn',
    /** Under each tip's name: why it helps, in a few words. */
    why: {
      obvious: 'Nhìn thấy là nhớ làm',
      attractive: 'Gắn với thứ bạn thích',
      easy: 'Bớt một bước, bớt ngại',
      satisfying: 'Xong là thấy vui',
      motive: 'Nhắc bạn vì sao mình bắt đầu',
    },
    progress: (n: number) => `Đang dùng ${n}/5 mẹo`,
    used: 'Đang dùng',
    unused: 'Chưa dùng',
    /** Opens the study behind a tip (vi.about.facts). */
    whyButton: 'Vì sao?',
    edit: 'Sửa',
    editFor: (label: string) => `Sửa ${label}`,
    addTip: 'Thêm mẹo',
    addFor: (label: string) => `Thêm mẹo ${label}`,
    addMotive: 'Viết lý do',
    /** Tapping one fills the field, to keep or change. */
    suggest: 'Chọn nhanh',
    suggestions: {
      obvious: ['Để sẵn ở chỗ dễ thấy', 'Dán giấy nhắc', 'Đặt cạnh việc ngay trước'],
      attractive: ['nghe nhạc yêu thích', 'uống một ly cà phê', 'lướt điện thoại 5 phút'],
      easy: ['Để sẵn đồ cần dùng', 'Chuẩn bị từ tối hôm trước', 'Bỏ bớt một bước'],
      satisfying: ['Gạch một dấu vào lịch', 'Tự khen mình một câu', 'Nghỉ tay 2 phút'],
      motive: ['Thấy khỏe hơn', 'Đầu óc thư thả', 'Làm gương cho con'],
    },
    bundleValue: (wanted: string) => `Sau đó được: ${wanted}`,
    prepAfter: (entry: string) => `Làm việc chuẩn bị này sau: ${entry}`,
    obviousField: 'Bạn sẽ để gì, ở đâu để nhìn thấy?',
    obviousPlaceholder: 'Đặt sách lên bàn ăn từ tối hôm trước',
    attractiveField: 'Việc bạn thích, chỉ làm sau khi xong thói quen này',
    attractivePlaceholder: 'lướt tin 5 phút',
    reframeLink: 'Hoặc viết một câu “Tôi được … vì …”',
    reframeField: 'Tôi được … vì …',
    reframePlaceholder: 'Tôi được ngồi yên với cuốn sách vì buổi sáng là của riêng tôi',
    bundleLink: 'Hoặc chọn một việc bạn thích làm sau đó',
    easyField: 'Chuẩn bị gì trước để bắt đầu chỉ mất vài giây?',
    easyPlaceholder: 'Kẹp sẵn bút chì vào trang đang đọc',
    prepEntryField: 'Làm việc chuẩn bị này sau',
    prepEntryNone: 'Chuẩn bị một lần là đủ',
    satisfyingField: 'Ngay khi xong, điều gì khiến bạn thấy dễ chịu?',
    satisfyingPlaceholder: 'Gạch chân câu thích nhất',
    satisfyingNote: 'Ghi lại chỉ cần một chạm, ngay trên dòng thói quen ở mục Ngày.',
    motiveField: 'Điều bạn thật sự muốn khi làm việc này',
    motivePlaceholder: 'đầu óc thư thả trước giờ làm',
    /** A one-time setup task, inside the card of the tip it came from. */
    taskLabel: (text: string) => `Làm một lần: ${lowerFirst(text)}`,
    /** Under a task just ticked, in place of a toast that would cover the card. */
    taskDone: 'Xong! Từ giờ bắt đầu dễ hơn.',
    saveFailed: 'Chưa lưu được thay đổi này. Hãy thử lại.',
  },

  // ----- T1b: Chỉnh thói quen, each action with one line on what it does -----
  actions: {
    edit: 'Sửa nội dung',
    editSub: 'Tên việc, nơi làm, giờ',
    schedule: 'Đổi lịch',
    reanchor: 'Gắn sau việc khác',
    reanchorSub: (anchor: string) => `Đang sau: ${anchor}`,
    pause: 'Tạm dừng',
    pauseSub: 'Những ngày dừng không tính là lỡ',
    resume: 'Tiếp tục',
    retire: 'Thôi thói quen này',
    retireSub: 'Có thể hoàn tác ngay sau đó',
    whyTwoMinutes: 'Vì sao lại là 2 phút?',
  },
  scheduleDialog: {
    title: 'Bao lâu một lần?',
  },
  pauseDialog: {
    title: 'Tạm dừng thói quen này? Những ngày tạm dừng không tính là lỡ, các lần đã làm vẫn được giữ.',
    confirm: 'Tạm dừng',
  },
  retireDialog: {
    title: (statement: string) =>
      `Thói quen này sẽ rời khỏi ngày của bạn. Các lần đã làm vẫn được tính cho người ${statement}.`,
    titleNoIdentity: 'Thói quen này sẽ rời khỏi ngày của bạn. Các lần đã làm vẫn được giữ.',
    confirm: 'Thôi thói quen này',
    keep: 'Giữ lại',
  },
  retired: (action: string) => `Đã thôi “${action}”.`,
  /** Toast after retiring a habit that carried others: "“{dep}” giờ gắn sau “{newAnchorLabel}”." */
  lifted: (dependent: string, anchor: string) => `“${dependent}” giờ gắn sau “${anchor}”.`,
  liftedMany: (n: number, anchor: string) => `${n} thói quen giờ gắn sau “${anchor}”.`,

  // ----- amber missed-twice block (T1 wireframe, Flow C) -----
  missedTwice: {
    text: 'Hai lần gần đây đều lỡ. Thường là vì thói quen đang hơi khó hoặc việc ngay trước chưa đủ để nhắc bạn bắt đầu.',
    shrink: 'Giảm cường độ',
    reanchor: 'Gắn sau việc khác',
    pause: 'Tạm dừng',
    keep: 'Giữ nguyên, hôm nay tôi làm',
    why: 'Vì sao?',
  },

  // ----- T1c: edit habit -----
  edit: {
    title: 'Sửa thói quen',
    identity: 'Thói quen này giúp bạn trở thành ai?',
    identityOption: (statement: string) => `Tôi là người ${statement}`,
    behavior: 'Việc sẽ làm khi đã quen',
    twoMinute: 'Cường độ bây giờ',
    location: 'Ở đâu',
    time: 'Khoảng mấy giờ',
    timeReset: 'Theo giờ việc ngay trước',
    levers: 'Cách để dễ giữ thói quen',
    missingBehavior: 'Viết việc bạn sẽ làm.',
    missingTwoMinute: 'Viết việc bạn làm mỗi lần.',
    missingLocation: 'Viết nơi bạn sẽ làm.',
  },
} as const;
