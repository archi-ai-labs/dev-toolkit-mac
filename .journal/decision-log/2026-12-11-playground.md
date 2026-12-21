# 2026-12-11 — Playground trong popover, nhìn như llmog

## Đã chốt

Sân thử nằm trong popover Dev Tools, tab Playground của nhóm AI. Khung NOW (`popover.html?view=playground`) đổi ngay sang `http://127.0.0.1:4400/playground.html`.

Màn chính chỉ còn tin nhắn và ô soạn. Chats, Temperature, Max tokens, System instruction và Templates nằm sau hai nút. Để trống temperature hoặc max tokens thì không gửi. Lịch sử và template ở `localStorage`. Enter gửi, Shift+Enter xuống dòng, `stream: true`.

Không mang React của llmog. Không có `/admin/playground/templates`. Nút Sân thử trên thanh sở chỉ huy đã bỏ.

Swift `NowBridge.views` nhận thêm `playground`. Không có dòng này thì `{open:"playground"}` bị trả `unknown view`.

## Vì sao

Popover file:// không gọi được localhost. Cầu app chỉ chuyển `/api/ai` và cắt ở 5 giây. Trang trên chính cổng thì `GET /v1/models` và `POST /v1/chat/completions` đi thẳng, câu trả lời được lâu hơn 5 giây.

## 2026-12-17 — Đã bỏ

Người dùng bỏ Sân thử: Buddy đã thay vai trò thử model. Gỡ tab Playground (nhóm AI), `view=playground` trong `NowBridge.views`, lối chuyển trong `popover.html`/`popover.js`, và xoá `now/public/playground.html`. Cổng AI (`/v1/models`, `/v1/chat/completions`) giữ nguyên.
