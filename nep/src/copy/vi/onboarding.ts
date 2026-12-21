// UI strings for the "onboarding" area. Plain strings, or functions for interpolation.
// Owned by the onboarding feature; every string must pass src/copy/copy.test.ts.
// Shared words (Tiếp, Quay lại, Để sau, Giữ nguyên, rating labels, schedule labels) live in common.ts.

export const onboarding = {
  /** ratingCounts as one sentence (the T4 summary line, and read out on O5, where the two bookends are
   *  not counted). Every count is shown, zeros included. */
  counts: (plus: number, minus: number, neutral: number, unrated = 0) =>
    `${plus} việc có giúp, ${neutral} việc không giúp cũng không cản, ${minus} việc đi ngược` +
    (unrated > 0 ? `, ${unrated} việc chưa đánh giá.` : '.'),

  welcome: {
    title: 'Bắt đầu từ chính ngày của bạn',
    body: 'Mất khoảng 3 phút.',
    /** The three parts of onboarding under the drawing, as a list. */
    pathLabel: 'Các bước',
    path: ['Kể lại một ngày', 'Bạn muốn trở thành ai', 'Gắn thói quen nhỏ'],
    iosIntro:
      'Trên iPhone, hãy thêm Nếp vào màn hình chính trước khi bắt đầu. Những gì bạn ghi trong Safari sẽ không hiện khi mở Nếp từ màn hình chính.',
    /** Rendered as an ordered list; the numbers come from the list, not the strings. */
    iosSteps: [
      'Chạm nút Chia sẻ ở thanh dưới của Safari.',
      'Chọn “Thêm vào Màn hình chính”.',
      'Mở Nếp từ màn hình chính.',
    ],
    iosStay: 'Tôi vẫn dùng trong Safari',
    start: 'Bắt đầu kể lại một ngày',
    restore: 'Khôi phục từ tệp',
    demo: 'Xem thử với dữ liệu mẫu',
  },

  list: {
    title: 'Kể lại một ngày bình thường, từ lúc thức dậy',
    lead: 'Mỗi dòng một việc, chưa cần đánh giá.',
    listLabel: 'Các việc trong ngày',
    caret: (label: string) => `Việc mới sẽ nằm sau “${label}”`,
    count: (n: number) => `${n} việc`,
    fewHint: 'Thường có 10 đến 20 việc, việc nhỏ cũng tính.',
    /** The small button beside the count; tapped with fewer than 3 entries, it says how many are left. */
    finish: 'Xong, kể hết rồi',
    finishMissing: (left: number) => `Kể thêm ${left} việc nữa`,
    chipsLabel: 'Gợi ý để nhớ lại:',
    /** The sheet behind the row's "+n": every suggestion left, by part of the day. */
    chipsSheet: 'Gợi ý để nhớ lại',
    chipParts: { morning: 'Buổi sáng', work: 'Giờ làm', evening: 'Buổi tối' },
    inputLabel: 'Việc tiếp theo',
    inputPlaceholder: 'Việc tiếp theo, ví dụ: Đánh răng',
    inputHint: 'Nhớ giờ thì gõ luôn: 6h45 đánh răng',
    /** Typed out in the empty field before the first entry, to show the form inputHint describes. */
    inputExample: '6h45 đánh răng',
    /** Before the day is told, the footer asks for the two bookend times, one question at a time. The
     *  question names the grid of time chips; the input takes any other time. */
    askWake: 'Mấy giờ bạn thức dậy?',
    askSleep: 'Mấy giờ bạn đi ngủ?',
    askWakeInput: 'Giờ thức dậy',
    askSleepInput: 'Giờ đi ngủ',
    clockExample: { wake: '6h20', sleep: '23h15' },
    askOther: (example: string) => `Giờ khác, ví dụ: ${example}`,
    timeUnread: (example: string) => `Chưa đọc được giờ, thử gõ ${example}`,
    /** In the time column of a bookend without a time; its row's name says noTime instead. */
    noTimeMark: '--:--',
    noTime: 'chưa có giờ',
    addAfter: 'Thêm sau việc này',
    /** The same button in a row's bar of five, where the row is right above it; read as addAfter. */
    addAfterShort: 'Thêm sau',
    /** A mark under the day strip. */
    stripHour: (h: number) => `${h}h`,
    labelField: 'Tên việc',
    timeField: 'Khoảng mấy giờ',
    scheduleField: 'Diễn ra',
    compound: (first: string, second: string) => `Tách thành 2 việc: “${first}” và “${second}”?`,
    split: 'Tách',
    compoundHelp: 'Tách ra thì sau này bạn có thể gắn thói quen mới ngay sau từng việc.',
    /** The three time prompts under a line, at most one at a time: earlier than waking up, later than
     *  going to bed, earlier than the timed line above. Each offers one fix and keepOrder. */
    outOfOrder: (aboveTime: string) => `Sớm hơn việc ở trên (${aboveTime}).`,
    move: 'Chuyển lên',
    keepOrder: 'Giữ nguyên',
    beforeWake: (wakeTime: string) => `Sớm hơn giờ dậy (${wakeTime}).`,
    moveWake: (time: string) => `Dậy lúc ${time}`,
    afterSleep: (sleepTime: string) => `Muộn hơn giờ ngủ (${sleepTime}).`,
    moveSleep: (time: string) => `Ngủ lúc ${time}`,
    /** Toast when a line just typed moved by its time, while the caret stays where the user was. */
    moved: (label: string, after: string) => `Đã xếp “${label}” sau “${after}”`,
    deleted: (label: string) => `Đã xóa “${label}”`,
    reanchorTitle: (n: number, label: string) =>
      `Có ${n} thói quen đang gắn sau “${label}”. Chuyển sang gắn sau việc nào?`,
    reanchorGroup: 'Chuyển sang gắn sau',
    reanchorOther: 'Chọn việc khác',
    reanchorConfirm: 'Chuyển và xóa',
  },

  editDay: {
    title: 'Sửa ngày bình thường',
    rerate: 'Đánh giá lại',
    inversions: (n: number) => `Có ${n} việc ghi giờ không theo thứ tự (giờ in đậm). Chạm vào việc để sửa giờ.`,
    /** Appended to the accessible name of a row whose time is out of order. */
    inversionMark: 'giờ không theo thứ tự',
  },

  identity: {
    title: 'Bạn muốn trở thành người như thế nào?',
    body: 'Một câu ngắn, sửa lại lúc nào cũng được.',
    placeholder: 'đọc sách',
    /** Accessible name of the n-th statement field (1-based); the visible prefix is "Tôi là người". */
    statementLabel: (n: number) => (n <= 1 ? 'Tôi là người' : `Tôi là người, câu thứ ${n}`),
    chips: [
      'đọc sách',
      'giữ sức khỏe',
      'ngủ đủ giấc',
      'viết code cẩn thận',
      'học điều mới mỗi ngày',
      'dành thời gian cho gia đình',
    ],
    outcomeWarning:
      'Câu này giống một kết quả muốn đạt hơn là một kiểu người. Thử viết về việc bạn sẽ làm đều đặn, ví dụ: “Tôi là người vận động mỗi ngày”.',
    keepStatement: 'Giữ câu này',
    addOutcome: 'Thêm kết quả mong muốn',
    outcomeLabel: 'Kết quả mong muốn',
    outcomePlaceholder: 'giảm 5 kg trước Tết',
    addAnother: 'Thêm một câu nữa',
    /** A chip tapped when all three statements are written. */
    full: 'Đã đủ ba câu. Bỏ bớt một câu rồi chọn câu khác.',
    missing: 'Viết vài chữ sau “Tôi là người”, hoặc chọn Để sau.',
  },

  rate: {
    /** Before the person, who is drawn in their own colour (peopleParts). */
    questionLead: 'Việc này có giúp bạn thành',
    question: (people: string) => `Việc này có giúp bạn thành ${people}?`,
    questionNoIdentity: 'Về lâu dài, việc này có giúp bạn không?',
    firstNote: 'Không có đúng sai. Cùng một việc có thể tốt với người này và không tốt với người khác.',
    counter: (i: number, n: number) => `Việc ${i} trên ${n}`,
    /** Under each jar's name: how many entries it holds. */
    jarCount: (n: number) => `${n} việc`,
    listLabel: 'Các việc trong ngày',
    rated: (spoken: string) => `đánh giá: ${spoken}`,
    unrated: 'chưa đánh giá',
    skip: 'Bỏ qua',
    addReason: 'Thêm lý do',
    reasonLabel: 'Vì sao?',
    notEveryDay: 'Không phải ngày nào cũng có?',
    scheduleLabel: 'Diễn ra',
    finish: 'Xem tổng kết',
  },

  summary: {
    title: 'Một ngày của bạn',
    /** The count tile of entries not rated yet, the only one while nothing is rated (the other three
     *  show vi.today.entry.ratingShort). */
    unrated: 'Chưa đánh giá',
    attachTitle: 'Làm thói quen đầu tiên khi nào?',
    noAnchors: 'Chưa có việc nào hợp để gắn vào.',
    editDay: 'Sửa ngày',
    cutDown: 'Bớt một việc đi ngược',
    /** Under cutDown: the first three names joined by ", ", then how many more there are. */
    cutDownNames: (names: string, more: number) => (more > 0 ? `${names} và ${more} việc khác` : names),
    seeDay: 'Xem ngày của tôi',
  },

  /** Memory-jogger chips (O2). Defaults for schedule and kind live in features/onboarding/chips.ts. */
  chips: {
    alarmOff: { label: 'Tắt báo thức', location: 'phòng ngủ' },
    alarmRings: { label: 'Chuông báo thức reo', location: 'phòng ngủ' },
    brushTeeth: { label: 'Đánh răng', location: 'phòng tắm' },
    glassOfWater: { label: 'Uống cốc nước', location: 'bếp' },
    makeCoffee: { label: 'Pha cà phê', location: 'bếp' },
    breakfast: { label: 'Ăn sáng', location: 'bàn ăn' },
    shower: { label: 'Tắm', location: 'phòng tắm' },
    leaveHome: { label: 'Ra khỏi nhà', location: 'cửa nhà' },
    sitAtDesk: { label: 'Ngồi vào bàn làm việc', location: 'bàn làm việc' },
    openLaptop: { label: 'Mở laptop', location: 'bàn làm việc' },
    morningMeeting: { label: 'Họp đầu ngày', location: 'văn phòng' },
    lunch: { label: 'Ăn trưa' },
    closeLaptop: { label: 'Gập laptop', location: 'bàn làm việc' },
    workEnds: { label: 'Hết giờ làm', location: 'văn phòng' },
    arriveHome: { label: 'Về đến nhà', location: 'cửa nhà' },
    changeClothes: { label: 'Thay quần áo', location: 'phòng ngủ' },
    dinner: { label: 'Ăn tối', location: 'bàn ăn' },
    washDishes: { label: 'Rửa bát', location: 'bếp' },
    chargePhone: { label: 'Sạc điện thoại', location: 'phòng ngủ' },
    intoBed: { label: 'Lên giường', location: 'phòng ngủ' },
  },

  /** Sample days on O2: a tap fills the day with one, to be edited. Times, schedules and the order live
   *  in features/onboarding/sampleDays.ts; labels shared with the chips come from `chips`. */
  samples: {
    title: 'Hoặc bắt đầu từ một ngày mẫu',
    lead: 'Điền sẵn rồi sửa cho giống ngày của bạn.',
    added: (n: number, name: string) => `Đã thêm ${n} việc của ngày “${name}”`,
    days: {
      office: 'Đi làm văn phòng',
      student: 'Sinh viên',
      home: 'Làm việc ở nhà',
      parent: 'Ở nhà chăm con',
    },
    items: {
      scrollPhone: { label: 'Lướt điện thoại trên giường', location: 'phòng ngủ' },
      nap: { label: 'Ngủ trưa' },
      social: { label: 'Lướt mạng xã hội' },
      goToClass: { label: 'Đi học', location: 'cửa nhà' },
      classStarts: { label: 'Vào lớp', location: 'trường' },
      library: { label: 'Tự học ở thư viện', location: 'thư viện' },
      backToRoom: { label: 'Về phòng trọ', location: 'cửa nhà' },
      homework: { label: 'Làm bài tập', location: 'bàn học' },
      readEmail: { label: 'Đọc email', location: 'bàn làm việc' },
      onlineMeeting: { label: 'Họp online', location: 'bàn làm việc' },
      cookLunch: { label: 'Nấu bữa trưa', location: 'bếp' },
      afternoonWork: { label: 'Làm việc buổi chiều', location: 'bàn làm việc' },
      exercise: { label: 'Tập thể dục' },
      watchMovie: { label: 'Xem phim', location: 'phòng khách' },
      cookBreakfast: { label: 'Nấu bữa sáng', location: 'bếp' },
      kidBreakfast: { label: 'Cho con ăn sáng', location: 'bàn ăn' },
      schoolRun: { label: 'Đưa con đi học', location: 'cửa nhà' },
      market: { label: 'Đi chợ', location: 'chợ' },
      cleanHouse: { label: 'Dọn nhà' },
      cookRice: { label: 'Nấu cơm trưa', location: 'bếp' },
      pickUpKid: { label: 'Đón con', location: 'trường' },
      bathKid: { label: 'Tắm cho con', location: 'phòng tắm' },
      cookDinner: { label: 'Nấu cơm tối', location: 'bếp' },
      kidToBed: { label: 'Cho con đi ngủ', location: 'phòng ngủ' },
    },
  },
} as const;
