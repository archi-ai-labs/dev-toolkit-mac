# Dev Tools: thiết kế

Skill dm-web đọc file này trước khi làm UI. Lệch với thư viện thì file này thắng, trừ quy tắc [cố định].
Mới có mục Quyết định; các mục khác (hướng đi, token, component dùng chung) chưa lập, chạy `/dm-web init` khi cần.

## Quyết định
| Ngày | Quyết định | Vì sao |
|---|---|---|
| 2026-12-12 | Nút mở trang web có icon quả địa cầu ở đầu và ↗ ở cuối. Phím tắt vẽ thành phím có viền (chữ trong ô vuông bo góc) ở dòng gợi ý chân panel; không viết trơn kiểu "O: Tronscan". Không gắn phím lên chính nút link: nhìn rối (người dùng bỏ, 12/12). | Người dùng (12/12): nhìn icon web là biết sẽ mở trình duyệt; ô có viền là hiểu ngay đó là phím để bấm. Đã gửi thành quy tắc chung cho thư viện dm-web. |
| 2026-12-11 | Không dùng Liquid Glass: mọi nền đặc, như trước 09/12. Đã gỡ NSGlassEffectView và các quy tắc `html.glass`. | Người dùng yêu cầu bỏ (11/12). Thử 09/12: rail và cột trang con cùng là kính thì khó phân biệt menu chính và menu phụ (design-review/2026-12-09-nav-levels.html). |

## Chưa rõ
- (chưa có)
