// UI strings for the "about" area. Plain strings, or functions for interpolation.
// Owned by the about feature; every string must pass src/copy/copy.test.ts ("%" is allowed here).
// Card copy is final and written in our own words (SPEC §4 A, revised by the §15 plain-language pass);
// keep it verbatim.

export const about = {
  title: 'Về phương pháp',
  /** Footer of the card list, and the last line of Cài đặt. */
  credit:
    'Dev Buddy dựa trên các ý tưởng trong sách Atomic Habits của James Clear, bản tiếng Việt là “Thay đổi tí hon, hiệu quả bất ngờ”. Nội dung được viết lại theo cách hiểu riêng, không trích nguyên văn.',

  cards: {
    nhin: {
      title: 'Trước hết, nhìn rõ ngày của mình',
      body: 'Phần lớn những gì ta làm mỗi ngày diễn ra mà không cần nghĩ. Muốn đổi một thói quen, trước hết phải thấy nó. Ghi lại một ngày bình thường và đánh giá từng việc, không phán xét, là bước đầu tiên.',
    },
    phieu: {
      title: 'Mỗi lần làm là một phiếu bầu',
      body: 'Bạn không thành người đọc sách nhờ một lần đọc thật dài. Mỗi lần mở sách, dù chỉ một trang, là một phiếu bầu cho con người đó. Dev Buddy vẽ mỗi phiếu thành một nét gạch, giống cách đếm phiếu khi bầu cử. Phiếu chỉ cộng thêm: một ngày không làm không xóa đi phiếu nào.',
    },
    gan: {
      title: 'Gắn thói quen vào việc sẵn có',
      body: 'Việc mới dễ nhớ nhất khi đi ngay sau một việc bạn vẫn làm mỗi ngày: việc cũ vừa xong là lúc làm việc mới. Câu “Sau khi [việc cũ], tôi sẽ [việc mới] ở [nơi]” nói rõ bạn làm lúc nào và ở đâu.',
    },
    'hai-phut': {
      title: 'Bắt đầu bằng 2 phút',
      body: 'Hãy bắt đầu bằng bản 2 phút của thói quen: một bản thật nhỏ, làm xong trong 2 phút, như đọc 1 trang thay vì 30 trang. Việc nhỏ đến mức khó từ chối thì ngày mệt bạn vẫn làm được. Làm đều quan trọng hơn làm nhiều. Khi đã quen, hãy nâng dần lên từng chút.',
    },
    'don-bay': {
      title: 'Cách để dễ giữ thói quen',
      body: 'Một thói quen dễ giữ hơn khi nó dễ thấy, hấp dẫn, dễ làm và làm xong thấy thỏa mãn. Lấy việc đọc sách làm ví dụ: sách nằm sẵn trên bàn, đọc cùng một tách trà ngon, chỉ cần mở một trang và đọc xong thì gạch chân câu mình thích nhất. Mỗi thói quen trong Dev Buddy có chỗ để ghi cả bốn điều này.',
    },
    'khong-lo-hai-lan': {
      title: 'Không để lỡ hai lần liền',
      body: 'Ai cũng có ngày lỡ. Một lần lỡ là chuyện bình thường. Điều cần tránh là lỡ luôn cả lần tiếp theo. Khi đã lỡ hai lần, thường là cách làm cần chỉnh: giảm cường độ hoặc gắn thói quen sau một việc khác.',
    },
    cham: {
      title: 'Kết quả đến chậm hơn công sức',
      /** `up` and `down` are formatCompound(compound(±0.01, 365)): "37,8" and "0,03". */
      body: (up: string, down: string) =>
        `Nếu mỗi ngày tốt hơn 1%, sau một năm bạn sẽ tốt hơn lúc đầu khoảng ${up} lần. Nếu mỗi ngày kém đi 1%, sau một năm bạn chỉ còn khoảng ${down} lần so với lúc đầu, gần như về không. Từng ngày hầu như không thấy khác biệt nên rất dễ bỏ cuộc trước khi kết quả kịp đến. Hãy đếm số lần làm, đừng đếm kết quả.`,
    },
    bot: {
      title: 'Bớt một thói quen',
      body: 'Muốn bớt một việc, hãy làm ngược lại: cho việc đó khó thấy hơn, kém hấp dẫn hơn, khó làm hơn và kém thỏa mãn hơn. Ví dụ, cất điều khiển TV vào ngăn kéo, hoặc nhờ một người cùng giữ cam kết với bạn. Thay vì chỉ bỏ, hãy tìm một việc khác đáp ứng cùng nhu cầu, như được nghỉ hay bớt căng thẳng.',
    },
    // v1.2 (SPEC §14.4 A). The list order lives in features/about/cards.ts.
    'vua-suc': {
      title: 'Vừa sức',
      body: 'Lúc mới bắt đầu, bản 2 phút nhẹ là đúng vì việc cần nhất là làm đều. Khi đã làm đều, một việc dễ giữ nhất khi nó chỉ khó hơn sức mình một chút: không dễ đến mức nhàm, không khó đến mức nản. Lúc đó người ta thường bỏ vì chán nhiều hơn vì khó. Những hôm chán mà vẫn làm là những hôm giữ thói quen lại. Thấy nhẹ quá thì nâng lên một chút, thấy nặng quá thì thu nhỏ lại.',
    },
    'nhin-lai': {
      title: 'Nhìn lại',
      body: 'Khi một việc đã thành thói quen, ta làm nó mà ít để ý, kể cả lúc nó đang lệch dần. Mỗi tuần, dành một phút xem lại mình đã làm gì, điều gì giúp và điều gì làm khó, để chỉnh sớm khi còn dễ. Vài tuần một lần, kể lại ngày bình thường để thấy điều gì đã đổi. Câu “Tôi là người…” cũng không cần giữ mãi: khi cuộc sống của bạn đổi, câu đó có thể đổi theo.',
    },
  },

  /** "Vì sao?" on each tip of Mẹo cho dễ làm: one study, what it measured, and its source. Each number
   *  is the study's own (Thorndike 2012 and Milkman 2014 abstracts, Dstillery's location data); none is
   *  added to another or applied to a habit it did not measure. */
  facts: {
    obvious: {
      number: '+26%',
      text: 'nước lọc bán ra, khi căng tin bày nước ở chỗ dễ thấy, dễ lấy',
      source: 'Thorndike và cộng sự, 2012',
    },
    attractive: {
      number: '+51%',
      text: 'số lần đi tập, khi người ta chỉ được nghe truyện yêu thích lúc ở phòng tập',
      source: 'Milkman và cộng sự, 2014. Hiệu quả rõ nhất ở mấy tuần đầu.',
    },
    easy: {
      number: '5 lần so với 1 lần',
      text: 'đi tập mỗi tháng: người ở cách phòng tập 6 km so với người ở cách 8 km',
      source: 'Dữ liệu điện thoại của 7,5 triệu người (Dstillery). Chỉ là tương quan.',
    },
    satisfying: {
      text: 'Thấy vui ngay lúc làm giúp người ta bền bỉ hơn là chỉ nghĩ tới mục tiêu xa.',
      source: 'Woolley và Fishbach, 2017',
    },
  },

  /** The button under a card that opens the tool it explains. */
  tools: {
    editDay: 'Sửa ngày bình thường',
    identities: 'Xem mục Bản thân',
    newHabit: 'Thêm thói quen mới',
    breakPick: 'Chọn việc muốn bớt',
    review: 'Nhìn lại tuần',
  },
} as const;
