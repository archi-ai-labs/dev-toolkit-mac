// UI strings for the "onboarding" area. Plain strings, or functions for interpolation.
// Owned by the onboarding feature; every string must pass src/copy/copy.test.ts.
// Shared words (Tiếp, Quay lại, Để sau, Giữ nguyên, rating labels, schedule labels) live in common.ts.

export const onboarding = {
  /** ratingCounts as one sentence (O5, and the T4 summary line). Every count is shown, zeros included. */
  counts: (plus: number, minus: number, neutral: number, unrated = 0) =>
    `${plus} việc có giúp, ${minus} việc đi ngược, ${neutral} việc không ảnh hưởng` +
    (unrated > 0 ? `, ${unrated} việc chưa đánh giá.` : '.'),

  welcome: {
    title: 'Bắt đầu từ chính ngày của bạn',
    body: 'Trước khi thêm thói quen mới, hãy xem một ngày bình thường của bạn đang có những gì. Mất khoảng 3 phút.',
    iosIntro:
      'Trên iPhone, hãy thêm Nếp vào màn hình chính trước khi bắt đầu. Dữ liệu trong Safari và trong ứng dụng ở màn hình chính được giữ riêng.',
    /** Rendered as an ordered list; the numbers come from the list, not the strings. */
    iosSteps: [
      'Chạm nút Chia sẻ ở thanh dưới của Safari.',
      'Chọn “Thêm vào Màn hình chính”.',
      'Mở Nếp từ màn hình chính.',
    ],
    iosStay: 'Tôi vẫn dùng trong Safari',
    start: 'Kể lại một ngày của tôi',
    restore: 'Khôi phục từ tệp',
    demo: 'Xem thử với dữ liệu mẫu',
  },

  list: {
    title: 'Kể lại một ngày bình thường, từ lúc thức dậy',
    lead: 'Chỉ ghi lại, chưa cần đánh giá. Mỗi dòng một việc. Mỗi chỗ nối giữa hai việc là một chỗ có thể gắn thói quen mới.',
    listLabel: 'Các việc trong ngày',
    caret: (label: string) => `Đang thêm sau: ${label}`,
    count: (n: number) => `${n} việc`,
    fewHint: 'Một ngày thường có 10 đến 20 việc như vậy. Việc nhỏ cũng tính: tắt báo thức, rót nước.',
    finish: 'Xong, tôi đã kể hết',
    finishMissing: 'Thêm ít nhất 3 việc nữa để tiếp tục.',
    chipsLabel: 'Gợi ý để nhớ lại:',
    inputLabel: 'Việc tiếp theo',
    inputPlaceholder: 'Việc tiếp theo, ví dụ: Đánh răng',
    inputHint: 'Nhớ giờ thì gõ luôn: 6h45 đánh răng',
    addAfter: 'Thêm sau việc này',
    labelField: 'Tên việc',
    timeField: 'Khoảng mấy giờ',
    scheduleField: 'Diễn ra',
    compound: (first: string, second: string) => `Tách thành 2 việc: “${first}” và “${second}”?`,
    split: 'Tách',
    compoundHelp: 'Mỗi việc riêng là một chỗ có thể gắn thói quen mới.',
    outOfOrder: (time: string, aboveTime: string) => `${time} đang đứng sau ${aboveTime}. Chuyển lên đúng chỗ?`,
    move: 'Chuyển',
    keepOrder: 'Giữ',
    /** The time is earlier than the wake bookend, which nothing can be placed above. */
    beforeWake: (time: string, wake: string, wakeTime: string) =>
      `${time} sớm hơn “${wake}” (${wakeTime}). Đổi giờ “${wake}” thành ${time}?`,
    moveWake: 'Đổi giờ',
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
    inversions: (n: number) => `Có ${n} việc có giờ không theo thứ tự. Chạm vào việc để sửa giờ.`,
    /** Appended to the accessible name of a row whose time is out of order. */
    inversionMark: 'giờ không theo thứ tự',
  },

  identity: {
    title: 'Bạn muốn trở thành người như thế nào?',
    body: 'Một câu thôi. Câu này dùng để đánh giá từng việc ở bước sau. Sửa lại lúc nào cũng được.',
    placeholder: 'đọc sách',
    /** Accessible name of the n-th statement field (1-based); the visible prefix is "Tôi là người". */
    statementLabel: (n: number) => (n <= 1 ? 'Tôi là người' : `Tôi là người, câu thứ ${n}`),
    chips: [
      'đọc sách',
      'giữ sức khỏe',
      'ngủ đủ giấc',
      'viết code cẩn thận',
      'học điều mới mỗi ngày',
      'có mặt cho gia đình',
    ],
    outcomeWarning:
      'Câu này nghe giống một kết quả. Thử viết về người làm được điều đó, ví dụ: “Tôi là người vận động mỗi ngày”.',
    keepStatement: 'Giữ câu này',
    addOutcome: 'Thêm kết quả mong muốn (không bắt buộc)',
    outcomeLabel: 'Kết quả mong muốn',
    outcomePlaceholder: 'giảm 5 kg trước Tết',
    addAnother: 'Thêm một người nữa',
    missing: 'Viết vài chữ sau “Tôi là người”, hoặc chọn Để sau.',
  },

  rate: {
    question: 'Việc này có giúp bạn trở thành người bạn muốn không?',
    questionNoIdentity: 'Về lâu dài, việc này có giúp bạn không?',
    firstNote: 'Không có đúng sai. Cùng một việc có thể tốt với người này và không tốt với người khác.',
    counter: (i: number, n: number) => `Việc ${i} trên ${n}`,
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
    title: 'Đây là một ngày của bạn',
    body: 'Chưa cần thay đổi gì. Nhìn rõ mình đang làm gì đã là bước đầu.',
    attachTitle: 'Gắn một thói quen nhỏ vào ngày của bạn',
    attachBody: 'Thói quen mới sẽ đi ngay sau một việc bạn vẫn làm mỗi ngày. Chọn một chỗ:',
    noAnchors: 'Chưa có việc nào diễn ra mỗi ngày. Bạn có thể đổi lịch của một việc trong Sửa ngày.',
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
} as const;
