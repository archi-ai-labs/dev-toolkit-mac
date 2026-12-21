# 2026-12-20 — Gửi file giữa các buddy qua LAN và Tailscale

## Đã chốt

Thả file hoặc thư mục vào buddy sẽ có lựa chọn "Gửi sang buddy khác…". Không có mã ghép, kiểu AirDrop: quét, chọn máy, gửi, bên kia bấm Nhận.

- Ngày 21/12 đổi ý: bỏ ghép cặp bằng mã 6 số (người dùng thấy rườm rà, muốn như AirDrop). Thay bằng hai đường:
  - **Máy của bạn qua Tailscale**: luôn gửi tới được, nếu `tailscale whois` cho biết địa chỉ đó cùng tài khoản Tailscale với máy này. Tailscale đã xác thực gói tin đến từ máy nào, nên không cần mã.
  - **Máy khác trong LAN**: chỉ thấy và gửi tới được máy này trong 10 phút sau khi bấm "Cho mạng LAN gửi tới" trong menu buddy. Hết giờ tự tắt.
- Máy nhận luôn được hỏi Nhận/Từ chối cho từng file, kể cả máy của bạn. Không trả lời trong 1 phút thì coi như từ chối. Máy LAN lần đầu gửi được ghi rõ "máy lạ, lần đầu gửi".
- File lưu thẳng vào `~/Downloads`. Trùng tên thì thêm số, không bao giờ ghi đè.
- Trước khi gửi, máy gửi đo tốc độ trên chính kết nối đó rồi báo thời gian ước tính. Máy nhận thấy cùng con số khi được hỏi. Lúc chạy có phần trăm và thời gian còn lại, bên nào cũng dừng được.
- Một cổng TCP `47820` dùng chung cho LAN và Tailscale. LAN tìm nhau bằng Bonjour `_devbuddy._tcp` (chỉ quảng bá khi LAN đang mở). Tailnet tìm bằng `tailscale status --json`: các Mac đang online cùng tài khoản. Máy tắt buddy vẫn hiện, ghi là đang tắt.
- Có công tắc "Nhận file từ máy của tôi" để tắt hẳn việc nhận.
- Giao diện (21/12): người dùng chọn hướng A, bảng gửi cạnh buddy (`Buddy/BuddyShareSheet.swift`). Chọn máy, báo thời gian, tiến độ, hỏi nhận và hai công tắc nhận file đều nằm trong bảng này; menu buddy › Buddy khác mở bảng ở phần Nhận file.

## An toàn

- Cổng chỉ mở khi đang nhận file và (máy có địa chỉ Tailscale hoặc LAN đang mở). Tắt buddy thì đóng cổng.
- Ai được vào, xét trước khi đọc byte nào: địa chỉ Tailscale cùng chủ (kết quả `whois` nhớ 10 phút), hoặc địa chỉ LAN/loopback khi LAN đang mở. Còn lại cắt ngay, không trả lời gì, tính một lần sai.
- Mỗi máy có một khoá ký Ed25519 riêng trong login keychain (`local.devtools.share`, account `identity`); id là 20 ký tự hex đầu của SHA-256 khoá đó. Đổi tên máy không giả được id.
- Lời chào mỗi kết nối: hai bên gửi khoá X25519 mới và ký toàn bộ lời chào (khoá tạm, khoá ký, tên hai bên). Kẻ đứng giữa đổi khoá hay tên thì chữ ký sai, kết nối bị cắt. Máy gửi kiểm máy trả lời đúng id đã thấy lúc quét.
- Sau đó mọi khung được niêm bằng ChaCha20-Poly1305, khoá riêng cho từng kết nối và từng chiều, nonce đếm. Khung bị sửa, phát lại hoặc đảo thứ tự đều không mở được.
- Giới hạn: khung JSON trước khi xác thực tối đa 4 KB, khung niêm tối đa 256 KB. Lời chào phải xong trong 10 giây, sau đó mỗi lần đọc chờ tối đa 120 giây. Tối đa 4 kết nối cùng lúc. Một địa chỉ sai 5 lần trong 10 phút thì bị chặn 10 phút. Mỗi lúc chỉ hỏi một lời mời. Phải còn trống đủ dung lượng file cộng thêm 1 GB.
- Tên file được làm sạch: bỏ thư mục, ký tự điều khiển, ký tự vô hình và ký tự đảo chiều (chặn kiểu `ảnh‮gpj.app`), bỏ dấu chấm đầu, cắt độ dài.
- Ghi vào file tạm ẩn (quyền 600), kiểm SHA-256 rồi mới đổi tên. Lỗi thì xoá. Gửi lố số byte đã khai thì ngắt.
- File nhận được gắn cờ quarantine, nên Gatekeeper kiểm tra như file tải về. Không tự mở.
- Khoá và tên máy đã ghép bằng mã (bản cũ) bị xoá một lần khi chạy bản mới.

## Chưa làm

- Mỗi lần thả chỉ gửi một file hoặc thư mục. Thư mục được nén zip bằng `ditto`.
- Đường Tailscale chưa thử giữa hai Mac thật (một Mac không tự gọi được địa chỉ Tailscale của chính nó). Quy tắc cùng chủ đã đối chiếu với `whois` thật. Đã thử qua pipe trong bộ nhớ (41 kiểm tra trong `Tests/Share`) và buddy giả qua loopback.
- Không chạy được khi buddy đang tắt.
