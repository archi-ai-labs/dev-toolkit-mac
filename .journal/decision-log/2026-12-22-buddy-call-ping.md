# 2026-12-22 — Ping và gọi thoại giữa các buddy

## Đã chốt với người dùng

- **Gọi** là gọi thoại, không có hình.
- **Ping** là chọc nhẹ kèm kết quả: buddy bên kia ngẩng lên, hiện tên người ping và **có kêu một tiếng**. Bên gửi thấy đã tới nơi và độ trễ, hoặc lý do chưa tới.
- Người nhận đang Im lặng, hẹn giờ tập trung hoặc trình chiếu thì không kêu, không hiện gì; ping và cuộc gọi nhỡ nằm trong Tin nhắn. Người gọi được báo "đang bận".
- Chỉ máy của bạn (Tailscale) và bạn tin cậy mới ping, gọi được.

## Cách làm

- Dùng lại nguyên kênh của gửi file và tin nhắn: cổng 47820, lời chào có chữ ký, khung niêm ChaCha20-Poly1305, luật ai được vào. Không thêm thư viện, không máy chủ.
- `ShareCall.swift`: giao thức và máy trạng thái, không dính AppKit. `CallAudio.swift`: micro và loa (AVAudioEngine, khử vọng của macOS). `BuddyCalls.swift`: ai được gọi, chuông, thẻ cạnh buddy.
- Nhận ra bản cũ: "pong" của bản mới có `v: 2`. Kiểm trước khi gửi "nudge" hay "call", nên bản cũ không bao giờ nhận lệnh lạ.
- Tiếng nói là PCM 16 kHz mono, mỗi khung 20 ms, khoảng 260 kbit/s mỗi chiều. Không nén: LAN và Tailscale dư sức, đổi lại ít mã và ít CPU. Byte đầu của khung ghi định dạng nên sau này thêm Opus được.
- Đi trên TCP nên khung không mất và không đảo thứ tự. Đường chậm thì bỏ tiếng cũ hơn 200 ms ở bên gửi và giữ tối đa 300 ms ở bên nhận, để không nói lệch nhau dần.
- Hai bên nói "here" mỗi 2 giây; 8 giây không nghe gì thì coi là mất kết nối. Đổ chuông 40 giây.
- Khung tiếng tới trước khi người nhận bấm Nghe bị coi là phá luật: ngắt, không phát.
- Hai bên gọi nhau cùng lúc: máy có id nhỏ hơn đi tiếp, bên kia đổ chuông. Vẫn phải bấm Nghe.
- Giới hạn do máy nhận đếm: ping 30 giây một lần, gọi 4 lần trong 5 phút.

## Bài học

- Đóng TCP ngay sau khi gửi chữ cuối ("no", "bye") trong khi bên kia còn đang gửi thì kernel trả RST và chữ cuối bị mất: người gọi thấy "mất kết nối" thay vì "đã từ chối". Bên nói lời cuối phải chờ bên kia đóng (tối đa 1 giây). Test bằng pipe không thấy lỗi này, chỉ TCP thật mới thấy.

## Chưa làm, chưa thử

- Chưa thử giữa hai Mac thật, và chưa nghe thử bằng micro và loa thật. Đã thử qua loopback với buddy giả (`Tests/Share/fake-buddy.sh ping`, `call`, `serve`) và buddy thật dùng tiếng giả.
- Chế độ Tập trung của macOS không đọc được từ app, nên không tính là đang bận.
- Buddy đang tắt thì không nhận được, và không để lại cuộc gọi nhỡ.
