import { placePhrase } from '../sentences';

// UI strings for the "habit" area. Plain strings, or functions for interpolation.
// Owned by the habit feature; every string must pass src/copy/copy.test.ts.
// SPEC §4 T1b (habit sheet), T1c (edit habit) and the amber missed-twice block (T1, Flow C).
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const habit = {
  // ----- T1b: tally block and counts -----
  tally: {
    heading: (statement: string) => `Phiếu cho người ${statement}`,
    headingNoIdentity: 'Phiếu đã có',
    label: (total: number, statement: string, windowCount: number) =>
      `${total} phiếu cho người ${statement}, ${windowCount} phiếu trong 4 tuần gần đây`,
    labelNoIdentity: (total: number, windowCount: number) => `${total} phiếu, ${windowCount} phiếu trong 4 tuần gần đây`,
    total: (n: number) => `Tổng cộng ${n} phiếu`,
    recent: (done: number, scheduled: number) => `Gần đây đã làm ${done} trong ${scheduled} lần theo lịch`,
    recoveries: (n: number) => `Đã quay lại ngay sau khi lỡ: ${n} lần`,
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
    notScheduled: 'Hôm nay không có lịch, nhưng làm vẫn được tính một phiếu.',
    beforeStart: (day: string) => `Bắt đầu từ ${day}, nhưng làm trước vẫn được tính một phiếu.`,
    tomorrow: 'ngày mai',
    paused: (since: string) => `Đang tạm dừng từ ${since}.`,
    sinceToday: 'hôm nay',
    resume: 'Tiếp tục',
  },

  // ----- T1b: dot calendar -----
  calendar: {
    heading: '5 tuần gần đây',
    /** "Thứ Ba 21/10: đã làm". */
    cell: (day: string, word: string) => `${day}: ${word}`,
    cellToday: (day: string, word: string) => `${day}, hôm nay: ${word}`,
    words: {
      done: 'đã làm',
      more: 'làm nhiều hơn',
      missed: 'không làm',
      unconfirmed: 'chưa ghi',
      skipped: 'nghỉ',
      notScheduled: 'không có lịch',
    },
    menu: {
      done: 'Đã làm',
      skipped: 'Nghỉ có lý do',
      missed: 'Không làm',
      clear: 'Chưa ghi',
    },
  },

  // ----- T1b: Mức mỗi lần (shrink, upgrade) -----
  level: {
    heading: 'Mức mỗi lần',
    daily: (text: string) => `Hiện tại: ${text}`,
    whenUsed: (behavior: string) => `Khi đã quen: ${behavior}`,
    shrink: 'Thu nhỏ lại',
    shrinkTitle: 'Nhỏ hơn nữa thì bạn sẽ làm gì?',
    shrinkPlaceholder: 'Ví dụ: chỉ lấy sách ra khỏi giá',
    shrinkMissing: 'Viết một bước nhỏ hơn.',
    shrinkDone: 'Đã thu nhỏ. Từ hôm nay, mức này là đủ.',
    upgradeLine: (done: number, window: number) =>
      `Bạn đã làm đều ${done} trong ${window} lần gần nhất ở mức này, hơn 3 tuần rồi. Nếu thấy nhẹ, có thể nâng một chút.`,
    upgrade: 'Nâng lên một chút',
    upgradeTitle: 'Từ nay mỗi lần bạn sẽ làm gì?',
    upgradeNote: 'Chỉ nên nâng một chút. Lúc nào thấy nặng, bạn có thể thu nhỏ lại ngay.',
    upgradeMissing: 'Viết việc bạn sẽ làm mỗi lần.',
  },

  // ----- v1.2: Goldilocks feel rating (SPEC §14.4 T1, T1b; §14.7) -----
  // The cue buttons reuse level.shrink and the existing 'Gắn sau việc khác' (missedTwice.reanchor).
  feel: {
    /** Group name of the three choices in the sheet, under "Mức mỗi lần". */
    ask: 'Hôm nay bạn thấy mức này thế nào?',
    /** Group name of the toast's choices: Ngày says "việc này", as the toast line does. */
    askToast: 'Hôm nay bạn thấy việc này nhẹ hay nặng?',
    toast: (action: string) => `Đã ghi: ${action}. Hôm nay bạn thấy việc này nhẹ hay nặng?`,
    toastMore: 'Đã ghi là làm nhiều hơn. Hôm nay bạn thấy việc này nhẹ hay nặng?',
    options: { light: 'Nhẹ quá', right: 'Vừa sức', heavy: 'Nặng quá' },
    spoken: { light: 'nhẹ quá', right: 'vừa sức', heavy: 'nặng quá' },
    reveal: 'Ghi cảm giác về mức này',
    why: 'Vì sao hỏi điều này?',
    /** `counts` is copy/reviewLines.recentFeelsText(recent). */
    recent: (counts: string) => `Gần đây bạn thấy mức này ${counts}.`,
    count: (feel: string, n: number) => `${feel} ${n} lần`,
    adviceLight: (done: number, window: number) =>
      `Hai lần gần đây bạn thấy mức này nhẹ quá, và đã làm đều ${done} trong ${window} lần gần nhất. Muốn thì nâng một chút. Giữ nguyên cũng tốt: thấy nhàm mà vẫn làm là chuyện bình thường.`,
    adviceLightStart: (done: number, window: number) =>
      `Bản 2 phút nhẹ là để dễ bắt đầu. Bạn đã làm đều ${done} trong ${window} lần gần nhất, hơn 3 tuần rồi. Muốn thì nâng một chút. Giữ nguyên cũng tốt.`,
    adviceHeavy: 'Lần gần nhất bạn thấy mức này nặng quá. Thu nhỏ lại một chút cũng được, bước nhỏ hơn vẫn tính là đã làm.',
    adviceCue: 'Mức này đã nhẹ mà vẫn có hôm bị lỡ. Khi đó thường là vì việc ngay trước chưa đủ để nhắc bạn bắt đầu, không phải vì khó.',
  },

  // ----- T1b: Thói quen này diễn ra thế nào (the habit loop) -----
  loop: {
    heading: 'Thói quen này diễn ra thế nào',
    term: (label: string) => `${label}:`,
    cue: 'Lúc bắt đầu',
    motive: 'Mong muốn',
    action: 'Hành động',
    reward: 'Phần thưởng',
    /** "sau khi pha cà phê, ở bàn ăn". The Dễ thấy setup is not spliced in: it is an instruction
     *  ("Đặt sách lên bàn ăn từ tối hôm trước"), shown in its own row under Cách để dễ giữ thói quen. */
    cueText: (lead: string, location: string) => `${lead}, ở ${placePhrase(location)}`,
    /** A habit whose anchor no longer resolves: only the place is known. */
    cuePlaceOnly: (location: string) => `ở ${placePhrase(location)}`,
    add: 'Thêm',
    addFor: (label: string) => `Thêm ${label}`,
    motiveField: 'Điều bạn thật sự muốn khi làm việc này',
    motivePlaceholder: 'đầu óc thư thả trước giờ làm',
    rewardField: 'Ngay khi xong, điều gì khiến bạn thấy dễ chịu?',
    rewardPlaceholder: 'Gạch chân câu thích nhất',
    frequencyGap: (days: string) =>
      `Việc ngay trước thói quen này không có vào ${days} nên những ngày đó không có gì nhắc bạn bắt đầu.`,
    /** `label` is the paused anchor habit's current level, so the reader knows which one to resume. */
    anchorPaused: (label: string) => `“${label}” đang tạm dừng nên chưa có gì nhắc bạn bắt đầu thói quen này.`,
    locationDiffers: (habitLocation: string, anchorLocation: string) =>
      `Thói quen ở ${placePhrase(habitLocation)}, còn việc ngay trước ở ${placePhrase(anchorLocation)}. Làm cùng một chỗ thường dễ nhớ hơn.`,
    moveTo: (location: string) => `Đổi về ${placePhrase(location)}`,
  },

  // ----- T1b: Cách để dễ giữ thói quen (the four laws) and the one-time tasks -----
  levers: {
    heading: 'Cách để dễ giữ thói quen',
    obvious: 'Dễ thấy',
    attractive: 'Hấp dẫn',
    easy: 'Dễ làm',
    satisfying: 'Thỏa mãn',
    edit: 'Sửa',
    add: 'Thêm',
    editFor: (label: string) => `Sửa ${label}`,
    addFor: (label: string) => `Thêm ${label}`,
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
    tasksHeading: 'Chuẩn bị một lần',
    taskDone: 'Đã xong một việc chuẩn bị. Từ giờ, bắt đầu thói quen này sẽ dễ hơn.',
    saveFailed: 'Chưa lưu được thay đổi này. Hãy thử lại.',
  },

  // ----- T1b: actions and their dialogs -----
  actions: {
    reanchor: 'Gắn sau việc khác',
    schedule: 'Đổi lịch',
    edit: 'Sửa',
    pause: 'Tạm dừng',
    resume: 'Tiếp tục',
    retire: 'Thôi thói quen này',
    whyTwoMinutes: 'Vì sao lại là 2 phút?',
  },
  scheduleDialog: {
    title: 'Bao lâu một lần?',
  },
  pauseDialog: {
    title: 'Tạm dừng thói quen này? Những ngày tạm dừng không tính là lỡ. Phiếu đã có vẫn giữ nguyên.',
    confirm: 'Tạm dừng',
  },
  retireDialog: {
    title: (statement: string) =>
      `Thói quen này sẽ rời khỏi ngày của bạn. Phiếu đã có vẫn được giữ cho người ${statement}.`,
    titleNoIdentity: 'Thói quen này sẽ rời khỏi ngày của bạn. Phiếu đã có vẫn được giữ.',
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
    shrink: 'Thu nhỏ lại',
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
    twoMinute: 'Mức mỗi lần',
    location: 'Ở đâu',
    time: 'Khoảng mấy giờ',
    timeReset: 'Theo giờ việc ngay trước',
    levers: 'Cách để dễ giữ thói quen',
    missingBehavior: 'Viết việc bạn sẽ làm.',
    missingTwoMinute: 'Viết việc bạn làm mỗi lần.',
    missingLocation: 'Viết nơi bạn sẽ làm.',
  },
} as const;
