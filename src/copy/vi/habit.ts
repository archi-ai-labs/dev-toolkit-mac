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
      `${total} phiếu cho người ${statement}, ${windowCount} trong 4 tuần gần đây`,
    labelNoIdentity: (total: number, windowCount: number) => `${total} phiếu, ${windowCount} trong 4 tuần gần đây`,
    total: (n: number) => `Tổng cộng ${n} phiếu`,
    recent: (done: number, scheduled: number) => `Nhịp gần đây: ${done} trong ${scheduled} lần theo lịch`,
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
      travel: 'Đi xa, không có tín hiệu',
      other: 'Lý do khác',
    },
    /** The same reasons inside a sentence ("Hôm nay nghỉ: ốm."). */
    restReasonsSpoken: {
      sick: 'ốm',
      rest: 'nghỉ có chủ đích',
      travel: 'đi xa, không có tín hiệu',
      other: 'lý do khác',
    },
    restLogged: 'Đã ghi: nghỉ hôm nay. Không tính là lỡ.',
    logged: (action: string) => `Đã ghi: ${action}`,
    done: 'Đã làm hôm nay.',
    doMore: 'Hôm nay làm nhiều hơn',
    doMoreDone: 'Đã ghi là làm nhiều hơn. Mức mỗi ngày vẫn là bản 2 phút.',
    unmark: 'Bỏ đánh dấu',
    unmarked: 'Đã bỏ đánh dấu',
    skipped: (reason: string) => `Hôm nay nghỉ: ${reason}.`,
    unskip: 'Bỏ ghi nghỉ',
    notScheduled: 'Hôm nay không theo lịch.',
    beforeStart: (day: string) => `Bắt đầu từ ${day}.`,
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
      notScheduled: 'không theo lịch',
    },
    menu: {
      done: 'Đã làm',
      skipped: 'Nghỉ có lý do',
      missed: 'Không làm',
      clear: 'Chưa ghi',
    },
  },

  // ----- T1b: Mức (shrink, upgrade) -----
  level: {
    heading: 'Mức',
    daily: (text: string) => `Mỗi ngày: ${text}`,
    whenUsed: (behavior: string) => `Khi đã quen: ${behavior}`,
    shrink: 'Thu nhỏ lại',
    shrinkTitle: 'Nhỏ hơn nữa là gì?',
    shrinkPlaceholder: 'Ví dụ: chỉ lấy sách ra khỏi giá',
    shrinkMissing: 'Viết một bước nhỏ hơn.',
    shrinkDone: 'Đã thu nhỏ. Từ hôm nay, mức này là đủ.',
    upgradeLine: (done: number, window: number) =>
      `Bạn đã làm đều ${done} trong ${window} lần gần nhất ở mức này, hơn 3 tuần rồi. Nếu thấy nhẹ, có thể nâng một chút.`,
    upgrade: 'Nâng mức',
    upgradeTitle: 'Mức tiếp theo là gì?',
    upgradeNote: 'Nâng một chút thôi. Lúc nào thấy nặng, thu nhỏ lại chỉ một chạm.',
    upgradeMissing: 'Viết mức tiếp theo.',
  },

  // ----- T1b: Vòng thói quen -----
  loop: {
    heading: 'Vòng thói quen',
    term: (label: string) => `${label}:`,
    cue: 'Tín hiệu',
    motive: 'Mong muốn',
    action: 'Hành động',
    reward: 'Phần thưởng',
    /** "sau khi pha cà phê, ở bàn ăn". The Dễ thấy setup is not spliced in: it is an instruction
     *  ("Đặt sách lên bàn ăn từ tối hôm trước"), shown in its own row under Bốn đòn bẩy. */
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
      `Việc gắn vào không có vào ${days}. Những ngày đó thói quen này không có tín hiệu.`,
    anchorPaused: 'Thói quen gắn vào đang tạm dừng.',
    locationDiffers: (habitLocation: string, anchorLocation: string) =>
      `Thói quen ở ${placePhrase(habitLocation)}, còn việc gắn vào ở ${placePhrase(anchorLocation)}. Cùng một chỗ thường dễ nhớ hơn.`,
    moveTo: (location: string) => `Đổi về ${placePhrase(location)}`,
  },

  // ----- T1b: Bốn đòn bẩy and the one-time tasks -----
  levers: {
    heading: 'Bốn đòn bẩy',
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
    reframeLink: 'Hoặc viết lại: Tôi được … vì …',
    reframeField: 'Tôi được … vì …',
    reframePlaceholder: 'Tôi được ngồi yên với cuốn sách vì buổi sáng là của riêng tôi',
    bundleLink: 'Hoặc chọn một việc bạn thích làm sau đó',
    easyField: 'Chuẩn bị gì trước để bắt đầu chỉ mất vài giây?',
    easyPlaceholder: 'Kẹp sẵn bút chì vào trang đang đọc',
    prepEntryField: 'Làm việc chuẩn bị này sau',
    prepEntryNone: 'Chỉ làm một lần',
    satisfyingField: 'Ngay khi xong, điều gì khiến bạn thấy dễ chịu?',
    satisfyingPlaceholder: 'Gạch chân câu thích nhất',
    satisfyingNote: 'Ghi lại chỉ cần một chạm, ngay trên dòng thói quen trong Ngày.',
    tasksHeading: 'Chuẩn bị một lần',
    taskDone: 'Xong một việc chuẩn bị. Từ giờ bắt đầu sẽ nhẹ hơn.',
    saveFailed: 'Chưa lưu được thay đổi này. Hãy thử lại.',
  },

  // ----- T1b: actions and their dialogs -----
  actions: {
    reanchor: 'Đổi việc gắn vào',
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
    title: 'Tạm dừng đến khi bạn bật lại. Phiếu đã có vẫn giữ nguyên.',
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
    text: 'Đã lỡ hai lần theo lịch gần nhất. Thường là do một trong hai điều: thói quen đang hơi khó, hoặc tín hiệu chưa đủ rõ.',
    shrink: 'Thu nhỏ lại',
    reanchor: 'Đổi việc gắn vào',
    pause: 'Tạm dừng',
    keep: 'Giữ nguyên, hôm nay tôi làm',
    why: 'Vì sao?',
  },

  // ----- T1c: edit habit -----
  edit: {
    title: 'Sửa thói quen',
    identity: 'Người này',
    identityOption: (statement: string) => `Tôi là người ${statement}`,
    behavior: 'Phiên bản đầy đủ',
    twoMinute: 'Phiên bản 2 phút hiện tại',
    location: 'Ở đâu',
    time: 'Khoảng mấy giờ',
    timeReset: 'Theo việc gắn vào',
    levers: 'Bốn đòn bẩy',
    missingBehavior: 'Viết việc bạn sẽ làm.',
    missingTwoMinute: 'Viết phiên bản 2 phút.',
    missingLocation: 'Viết nơi bạn sẽ làm.',
  },
} as const;
