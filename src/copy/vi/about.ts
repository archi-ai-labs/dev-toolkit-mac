// UI strings for the "about" area. Plain strings, or functions for interpolation.
// Owned by the about feature; every string must pass src/copy/copy.test.ts ("%" is allowed here).
// Card copy is final and written in our own words (SPEC §4 A); keep it verbatim.

export const about = {
  title: 'Về phương pháp',
  /** Footer of the card list, and the last line of Cài đặt. */
  credit:
    'Ứng dụng dựa trên các ý tưởng trong sách Atomic Habits của James Clear. Nội dung được viết lại theo cách hiểu riêng, không trích nguyên văn.',

  cards: {
    nhin: {
      title: 'Bắt đầu bằng việc nhìn',
      body: 'Phần lớn những gì ta làm mỗi ngày diễn ra mà không cần nghĩ. Muốn đổi một thói quen, trước hết phải thấy nó. Ghi lại một ngày bình thường và đánh giá từng việc, không phán xét, là bước đầu tiên.',
    },
    phieu: {
      title: 'Mỗi lần làm là một phiếu',
      body: 'Bạn không trở thành một người đọc sách nhờ một lần đọc thật dài. Mỗi lần mở sách là một phiếu cho con người đó. Phiếu chỉ cộng thêm. Một ngày không làm không xóa đi phiếu nào.',
    },
    gan: {
      title: 'Gắn vào việc sẵn có',
      body: 'Việc bạn đã làm mỗi ngày là tín hiệu tốt nhất cho việc mới. Câu “Sau khi [việc cũ], tôi sẽ [việc mới] ở [nơi]” cho thói quen một thời điểm và một chỗ cụ thể.',
    },
    'hai-phut': {
      title: 'Bắt đầu bằng 2 phút',
      body: 'Phiên bản nhỏ đến mức không thể từ chối giúp bạn có mặt mỗi ngày. Có mặt đều đặn quan trọng hơn làm nhiều. Khi đã quen, nâng dần lên từng chút.',
    },
    'don-bay': {
      title: 'Bốn đòn bẩy',
      body: 'Một thói quen dễ giữ hơn khi tín hiệu dễ thấy, việc làm có gì đó hấp dẫn, bắt đầu thật dễ, và kết thúc bằng một cảm giác dễ chịu ngay lúc đó. Mỗi thói quen trong Nếp có chỗ cho cả bốn điều này.',
    },
    'khong-lo-hai-lan': {
      title: 'Không lỡ hai lần',
      body: 'Ai cũng có ngày lỡ. Một lần lỡ là chuyện bình thường. Điều cần tránh là để lần lỡ thứ hai nối tiếp. Khi đã lỡ hai lần, thường là hệ thống cần chỉnh: thu nhỏ việc lại, hoặc đổi tín hiệu.',
    },
    cham: {
      title: 'Kết quả đến chậm hơn công sức',
      /** `up` and `down` are formatCompound(compound(±0.01, 365)): "37,8" and "0,03". */
      body: (up: string, down: string) =>
        `Tốt hơn 1% mỗi ngày, sau một năm bạn sẽ ở mức khoảng ${up} lần so với lúc đầu. Kém đi 1% mỗi ngày, bạn còn khoảng ${down}. Ngày nào cũng gần như không thấy khác biệt, nên rất dễ bỏ cuộc trước khi kết quả kịp đến. Hãy đếm số lần làm, đừng đếm kết quả.`,
    },
    bot: {
      title: 'Bớt một thói quen',
      body: 'Muốn bớt một việc, hãy làm ngược bốn đòn bẩy: giấu tín hiệu đi, nghĩ đến cái giá của nó, thêm bước cản, và để một người cùng giữ lời với bạn. Thay vì chỉ bỏ, hãy tìm việc khác đáp ứng cùng nhu cầu.',
    },
  },

  /** The button under a card that opens the tool it explains. */
  tools: {
    editDay: 'Sửa ngày bình thường',
    identities: 'Xem Bản thân',
    newHabit: 'Thêm thói quen mới',
    breakPick: 'Chọn việc muốn bớt',
  },
} as const;
