import { placePhrase } from '../sentences';

// UI strings for the "wizard" area. Plain strings, or functions for interpolation.
// Owned by the wizard feature; every string must pass src/copy/copy.test.ts.
// Shared words (Tiếp, Quay lại, Đóng, Giữ nguyên, Viết lại, schedule labels) live in common.ts.
// A place is spliced after "ở" through placePhrase, so a typed "ở nhà" never reads "ở ở nhà".
export const wizard = {
  // ----- frame (SPEC §4 W, Flow B rules) -----
  closed: 'Đã lưu nháp. Bạn có thể làm tiếp ở mục Ngày.',
  emptyDay: 'Hãy kể lại ngày của bạn trước. Thói quen mới sẽ được gắn ngay sau một việc trong ngày đó.',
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
  reanchorFailed: 'Chưa gắn sang việc khác được. Hãy thử lại.',
  /** One part of the line shown before the anchor step: "Mở sách, đọc 1 trang." */
  part: (text: string) => `${text}.`,
  /** Live sentence while no anchor is chosen yet. `action` arrives lower-cased. */
  sentenceNoAnchor: (action: string, location?: string) =>
    placePhrase(location) ? `Tôi sẽ ${action} ở ${placePhrase(location)}.` : `Tôi sẽ ${action}.`,

  /** Messages under a disabled primary, per missing draft field. */
  missing: {
    identity: 'Chọn một câu “Tôi là người…” hoặc tự viết.',
    behavior: 'Viết việc bạn sẽ làm.',
    twoMinute: 'Viết việc bạn làm trong 2 phút.',
    anchor: 'Chọn một việc trong danh sách.',
    location: 'Viết nơi bạn sẽ làm.',
  },

  // ----- W-identity -----
  identity: {
    title: 'Thói quen này giúp bạn trở thành ai?',
    sub: 'Mỗi lần làm thói quen này là thêm một lần bạn là người mình muốn trở thành.',
    option: (statement: string) => `Tôi là người ${statement}`,
    other: 'Tự viết câu khác…',
    placeholder: 'đọc sách',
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
    title: 'Nếu chỉ có 2 phút, bạn sẽ làm gì?',
    sub: 'Bản 2 phút là bước nhỏ nhất của việc bạn vừa viết. Mỗi lần chỉ cần làm bước này là đủ để ghi “Đã làm”.',
    warning: 'Việc này có vẻ mất hơn 2 phút. Thử chỉ giữ bước đầu tiên.',
    shrink: 'Giảm cường độ',
    footnote: (behavior: string) => `“${behavior}” được giữ lại để làm khi đã quen. Bạn tự quyết khi nào tăng cường độ.`,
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
      `“${label}” mới làm ${done} trong ${window} lần gần nhất. Khi làm được ${needed} trong ${window} lần, bạn có thể gắn việc mới ngay sau nó.`,
    /** A young habit (consistency.full false): it has had only `times` scheduled times so far, so it is
     *  described by its age, never as missing times it has not had. */
    notConsistentYoung: (label: string, times: number, needed: number) =>
      `“${label}” mới có ${times} lần theo lịch. Khi đã làm được ${needed} lần, bạn có thể gắn việc mới ngay sau nó.`,
    afterSleep: 'Sau khi đi ngủ thì không còn việc nào trong ngày.',
    /** An entry with a live break plan (SPEC §13.6 "Interaction with anchors"). */
    unavailableBreak: (label: string) => `Bạn đang bớt “${label}” nên không gắn được việc mới ngay sau nó.`,
    noEligible: 'Chưa có việc nào diễn ra vào các ngày bạn chọn.',
    addEntry: 'Thêm một việc vào ngày của bạn',
    unavailableAnymore: 'Không gắn được vào việc này nữa. Hãy chọn một việc khác.',

    vague: (label: string) =>
      `“${label}” là một khoảng thời gian, chưa phải một việc cụ thể. Thói quen dễ nhớ hơn khi đi ngay sau một việc rõ ràng, ví dụ: sau khi rót cà phê, sau khi gập laptop.`,
    editEntry: 'Sửa việc này',
    entryLabelField: 'Tên việc',
    keepChoice: 'Vẫn chọn',
    frequencyGap: (days: string) =>
      `Việc này không có vào ${days} nên những ngày đó không có gì nhắc bạn làm thói quen mới.`,
    onlyOn: (schedule: string) => `Chỉ làm vào ${schedule}`,
    pickOther: 'Chọn việc khác',
    chaining: (anchor: string, tail: string) =>
      `Sau “${anchor}” đã có “${tail}”. Gắn tiếp sau “${tail}” để thứ tự rõ ràng?`,
    chainAfterTail: (tail: string) => `Gắn sau “${tail}”`,
    keepAnchor: (anchor: string) => `Vẫn gắn sau “${anchor}”`,
    standsAfter: (tail: string) => `Thói quen mới sẽ đứng sau “${tail}” trong ngày của bạn.`,

    locationLabel: 'Ở đâu',
    locationDiffers: (habitLocation: string, anchorLocation: string) =>
      `Thói quen ở ${placePhrase(habitLocation)}, còn việc ngay trước ở ${placePhrase(anchorLocation)}. Làm cùng một chỗ thường dễ nhớ hơn.`,
    useAnchorLocation: (anchorLocation: string) => `Đổi về ${placePhrase(anchorLocation)}`,
    timeLabel: 'Lúc',
    followAnchor: 'Theo giờ việc ngay trước',
    spareQuestion: 'Lúc đó bạn thường có 2 phút rảnh không?',
    spareYes: 'Có',
    spareRushed: 'Thường vội',
  },

  // ----- W-review -----
  review: {
    title: 'Xem lại và bắt đầu',
    votesFor: (statement: string) => `Mỗi lần làm là thêm một lần là người ${statement}`,
    later: (behavior: string) => `Khi đã quen: ${behavior}`,
    startToday: (schedule: string) => `${schedule}, bắt đầu từ hôm nay.`,
    startTomorrow: (schedule: string, anchor: string) =>
      `${schedule}, bắt đầu từ ngày mai, vì hôm nay đã qua giờ ${anchor}.`,
    tinyCounts: 'Mỗi lần chỉ cần làm bản 2 phút là đủ.',
    levers: 'Cách để dễ giữ thói quen (không bắt buộc)',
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
    lead: (label: string, need: string) => `Thay cho “${label}”, đáp ứng cùng nhu cầu: ${need}.`,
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
      toReframe: 'Hoặc viết một câu “Tôi được … vì …”',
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
      note: 'Ghi lại chỉ cần một chạm, ngay trên dòng thói quen ở mục Ngày.',
    },
    motive: {
      name: 'Lý do của bạn',
      prompt: 'Điều bạn thật sự muốn khi làm việc này',
      placeholder: 'đầu óc thư thả trước giờ làm',
    },
    rewardConflict: (statement: string) => `Phần thưởng này có đi ngược với người ${statement} không?`,
    changeReward: 'Đổi phần thưởng',
    keepReward: 'Không, giữ nguyên',
  },
} as const;
