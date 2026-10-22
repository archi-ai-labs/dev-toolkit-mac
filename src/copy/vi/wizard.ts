import { placePhrase } from '../sentences';

// UI strings for the "wizard" area. Plain strings, or functions for interpolation.
// Owned by the wizard feature; every string must pass src/copy/copy.test.ts.
// Shared words (Tiếp, Quay lại, Đóng, Giữ nguyên, Viết lại, schedule labels) live in common.ts.
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const wizard = {
  // ----- frame (SPEC §4 W, Flow B rules) -----
  closed: 'Đã lưu nháp. Bạn có thể làm tiếp từ Ngày.',
  emptyDay: 'Kể lại ngày của bạn trước, để thói quen mới có chỗ gắn vào.',
  /** "Thêm thói quen mới" while a draft the user wrote into is waiting: continue it, or start over. */
  pendingDraft: {
    title: (what: string) => `Bạn đang thêm dở: ${what}`,
    fallback: 'một thói quen mới',
    body: 'Làm tiếp thói quen này, hoặc bỏ nó để bắt đầu thói quen mới.',
    resume: 'Làm tiếp',
    startOver: 'Bỏ, thêm thói quen mới',
  },
  /** Bắt đầu refused for a reason the steps cannot show (the data changed meanwhile). The draft stays. */
  commitFailed: 'Chưa tạo được thói quen này. Hãy xem lại các bước rồi thử lại.',
  reanchorFailed: 'Chưa đổi được việc gắn vào. Hãy thử lại.',
  /** One part of the line shown before the anchor step: "Mở sách, đọc 1 trang." */
  part: (text: string) => `${text}.`,
  /** Live sentence while no anchor is chosen yet. `action` arrives lower-cased. */
  sentenceNoAnchor: (action: string, location?: string) =>
    placePhrase(location) ? `Tôi sẽ ${action} ở ${placePhrase(location)}.` : `Tôi sẽ ${action}.`,

  /** Messages under a disabled primary, per missing draft field. */
  missing: {
    identity: 'Chọn hoặc viết một người.',
    behavior: 'Viết việc bạn sẽ làm.',
    twoMinute: 'Viết phiên bản 2 phút.',
    anchor: 'Chọn một việc để gắn vào.',
    location: 'Viết nơi bạn sẽ làm.',
  },

  // ----- W-identity -----
  identity: {
    title: 'Thói quen này giúp bạn trở thành ai?',
    sub: 'Mỗi lần làm là một phiếu cho người này.',
    option: (statement: string) => `Tôi là người ${statement}`,
    other: 'Một người khác…',
    placeholder: 'đọc sách',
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
  },

  // ----- W-behavior -----
  behavior: {
    title: (statement: string) => `Một người ${statement} sẽ làm gì?`,
    titleNoIdentity: 'Bạn muốn làm gì đều đặn?',
    placeholder: 'Bắt đầu bằng động từ, ví dụ: Đọc sách 20 phút',
    hint: 'Không cần mục tiêu hay ngày kết thúc. Đây là việc bạn sẽ lặp lại.',
    scheduleLabel: 'Bao lâu một lần?',
    outcomeWarning:
      'Việc này nghe giống một kết quả. Thử viết hành động lặp lại được, ví dụ: “Chạy bộ 15 phút” thay vì “Giảm 5 kg”.',
  },

  // ----- W-tiny -----
  tiny: {
    title: 'Phiên bản 2 phút là gì?',
    sub: 'Bước nhỏ nhất vẫn tính là đã làm. Đây là mức bạn ghi lại mỗi ngày.',
    warning: 'Phiên bản này có vẻ dài hơn 2 phút. Thử chỉ bước đầu tiên thôi.',
    shrink: 'Thu nhỏ lại',
    footnote: (behavior: string) => `“${behavior}” được giữ làm mức sau này. Bạn tự quyết khi nào nâng lên.`,
    why: 'Vì sao lại là 2 phút?',
  },

  // ----- W-anchor -----
  anchor: {
    title: 'Ngay sau việc nào bạn sẽ làm?',
    attachedTo: (label: string, time?: string) => (time ? `Gắn sau: ${label}, khoảng ${time}` : `Gắn sau: ${label}`),
    change: 'Đổi',
    best: 'Phù hợp nhất',
    bestRushed: 'Thử một trong các việc này:',
    others: 'Các việc khác trong ngày',
    habitLabel: (twoMinute: string) => `${twoMinute} (thói quen của bạn)`,
    notOn: (days: string) => `Không có vào ${days}`,
    notConsistent: (label: string, done: number, window: number, needed: number) =>
      `“${label}” mới làm ${done} trong ${window} lần gần nhất. Khi đã đều hơn (cần ${needed}), bạn có thể gắn việc mới ngay sau nó.`,
    /** A young habit (consistency.full false): it has had only `times` scheduled times so far, so it is
     *  described by its age, never as missing times it has not had. */
    notConsistentYoung: (label: string, times: number, needed: number) =>
      `“${label}” mới có ${times} lần theo lịch. Khi đã làm được ${needed} lần, bạn có thể gắn việc mới ngay sau nó.`,
    afterSleep: 'Sau khi đi ngủ thì không còn việc nào trong ngày.',
    /** An entry with a live break plan (SPEC §13.6 "Interaction with anchors"). */
    unavailableBreak: (label: string) => `Bạn đang bớt “${label}”, nên việc mới không gắn sau nó.`,
    noEligible: 'Chưa có việc nào diễn ra vào các ngày bạn chọn.',
    addEntry: 'Thêm một việc vào ngày của bạn',
    unavailableAnymore: 'Không gắn được vào việc này nữa. Hãy chọn một việc khác.',

    vague: (label: string) =>
      `“${label}” là một khoảng thời gian. Chính xác là ngay sau hành động nào? Ví dụ: sau khi rót cà phê, sau khi gập laptop.`,
    editEntry: 'Sửa việc này',
    entryLabelField: 'Tên việc',
    keepChoice: 'Vẫn chọn',
    frequencyGap: (days: string) =>
      `Việc này không có vào ${days}. Những ngày đó thói quen mới sẽ không có tín hiệu.`,
    onlyOn: (schedule: string) => `Chỉ làm ${schedule}`,
    pickOther: 'Chọn việc khác',
    chaining: (anchor: string, tail: string) =>
      `Sau “${anchor}” đã có “${tail}”. Gắn tiếp sau “${tail}” để thứ tự rõ ràng?`,
    chainAfterTail: (tail: string) => `Gắn sau “${tail}”`,
    keepAnchor: (anchor: string) => `Vẫn gắn sau “${anchor}”`,
    standsAfter: (tail: string) => `Sẽ đứng sau “${tail}” trong ngày của bạn.`,

    locationLabel: 'Ở đâu',
    locationDiffers: (habitLocation: string, anchorLocation: string) =>
      `Thói quen ở ${placePhrase(habitLocation)}, còn việc gắn vào ở ${placePhrase(anchorLocation)}. Cùng một chỗ thường dễ nhớ hơn.`,
    useAnchorLocation: (anchorLocation: string) => `Đổi về ${placePhrase(anchorLocation)}`,
    timeLabel: 'Lúc',
    followAnchor: 'Theo việc gắn vào',
    spareQuestion: 'Lúc đó bạn thường có 2 phút rảnh không?',
    spareYes: 'Có',
    spareRushed: 'Thường vội',
  },

  // ----- W-review -----
  review: {
    title: 'Xem lại và bắt đầu',
    votesFor: (statement: string) => `Phiếu cho: người ${statement}`,
    later: (behavior: string) => `Khi đã quen: ${behavior}`,
    startToday: (schedule: string) => `${schedule}, bắt đầu từ hôm nay.`,
    startTomorrow: (schedule: string, anchor: string) =>
      `${schedule}, bắt đầu từ ngày mai, vì hôm nay đã qua giờ ${anchor}.`,
    tinyCounts: 'Phiên bản 2 phút đã tính là xong.',
    levers: 'Làm cho dễ thành công (không bắt buộc)',
    leversSub: 'Điền điều nào bạn nghĩ ra ngay, còn lại để sau.',
    pacingLastWeek:
      'Bạn đang có 1 thói quen mới bắt đầu tuần trước. Thêm từng thói quen một thường dễ giữ hơn.',
    pacingDaysAgo:
      'Bạn đang có 1 thói quen mới bắt đầu mấy ngày trước. Thêm từng thói quen một thường dễ giữ hơn.',
    start: 'Bắt đầu',
    backToEdit: 'Quay lại sửa',
  },

  // ----- replacement habit started from a break plan (SPEC §13.4 hand-off) -----
  replacement: {
    /** W-behavior lead. `need` arrives lower-cased. */
    lead: (label: string, need: string) => `Thay cho “${label}”, cùng đáp ứng nhu cầu: ${need}.`,
    leadNoNeed: (label: string) => `Thay cho “${label}”.`,
    suggestLabel: 'Gợi ý',
    reviewLine: (label: string) => `Thói quen này thay cho “${label}”.`,
    /** Behavior suggestions by the need the habit being cut down meets (domain replacementNeed). */
    chips: {
      stress: ['Hít thở chậm 5 phút', 'Đi bộ quanh nhà 10 phút'],
      rest: ['Nhắm mắt nghe một bài nhạc', 'Duỗi người vài động tác rồi ngồi dậy'],
      entertainment: ['Đọc sách 20 phút', 'Nghe nhạc không nhìn màn hình'],
      connection: ['Gọi điện cho người nhà', 'Nhắn hỏi thăm một người bạn'],
      avoidance: ['Làm việc khó trong 10 phút', 'Viết ra bước đầu tiên của việc khó'],
    },
  },

  // ----- LeversFields (wizard review and T1c edit habit) -----
  levers: {
    obvious: {
      name: 'Dễ thấy',
      prompt: 'Bạn sẽ để gì, ở đâu để nhìn thấy?',
      placeholder: 'Đặt sách lên bàn ăn từ tối hôm trước',
    },
    attractive: {
      name: 'Hấp dẫn',
      prompt: 'Việc bạn thích, chỉ làm sau khi xong thói quen này',
      placeholder: 'lướt tin 5 phút',
      toReframe: 'Hoặc viết lại: Tôi được … vì …',
      reframePrompt: 'Tôi được … vì …',
      reframePlaceholder: 'Tôi được ngồi yên với cuốn sách vì buổi sáng là của riêng tôi',
      toBundle: 'Hoặc chọn một việc bạn thích để làm sau đó',
    },
    easy: {
      name: 'Dễ làm',
      prompt: 'Chuẩn bị gì trước để bắt đầu chỉ mất vài giây?',
      placeholder: 'Kẹp sẵn bút chì vào trang đang đọc',
      attachLabel: 'Làm việc chuẩn bị này sau:',
      attachNone: 'Chuẩn bị một lần là đủ',
      entryOption: (label: string, time?: string) => (time ? `${time} ${label}` : label),
    },
    satisfying: {
      name: 'Thỏa mãn',
      prompt: 'Ngay khi xong, điều gì khiến bạn thấy dễ chịu?',
      placeholder: 'Gạch chân câu thích nhất',
      note: 'Ghi lại chỉ cần một chạm, ngay trên dòng thói quen trong Ngày.',
    },
    motive: {
      name: 'Mong muốn',
      prompt: 'Điều bạn thật sự muốn khi làm việc này',
      placeholder: 'đầu óc thư thả trước giờ làm',
    },
    rewardConflict: (statement: string) => `Phần thưởng này có đi ngược với người ${statement} không?`,
    changeReward: 'Đổi phần thưởng',
    keepReward: 'Không, giữ nguyên',
  },
} as const;
