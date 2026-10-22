# Nếp

Nếp là web app chạy trên điện thoại, biến phương pháp trong sách Atomic Habits (James Clear) thành công cụ dùng hằng ngày. Người dùng kể lại một ngày bình thường của mình (Habits Scorecard), đánh giá từng việc, rồi gắn một thói quen nhỏ ngay sau một việc đã làm mỗi ngày (habit stacking). Mỗi lần làm thói quen được ghi thành một phiếu cho con người mà họ muốn trở thành.

Bản đầu tiên chỉ có giao diện web. Code đã tuân theo các ràng buộc để sau này đóng gói thành app native bằng Capacitor mà không phải viết lại.

## Chạy app

Cần Node 24 và npm 11.

```bash
npm install
```

```bash
npm run dev
```

Dev server mở ở `http://localhost:5173` và nghe cả trong mạng LAN nên điện thoại cùng Wi-Fi mở được qua `http://<ip-máy>:5173`. App chỉ dùng dữ liệu trên máy, không gọi network.

Muốn xem nhanh mọi trạng thái của màn Ngày, chọn "Xem thử với dữ liệu mẫu" ở màn chào hoặc trong Cài đặt. Dữ liệu mẫu nằm ở profile riêng nên không trộn với dữ liệu thật.

## Kiểm tra

| Lệnh | Việc làm |
|---|---|
| `npm run typecheck` | Chạy TypeScript ở chế độ build |
| `npm run lint` | Chạy oxlint |
| `npm run test:run` | Chạy toàn bộ test theo múi giờ Asia/Ho_Chi_Minh |
| `npm run test:tz` | Chạy lại test domain theo múi giờ America/New_York để bắt lỗi DST |
| `npm run check` | Chạy cả bốn lệnh trên |
| `npm run build` | Typecheck rồi build bản production vào `dist/`, kèm service worker |

## Cấu trúc

| Thư mục | Nội dung |
|---|---|
| `src/domain` | Logic thuần: kiểu dữ liệu, lịch, nhịp "không lỡ hai lần", chọn chỗ gắn, dòng thời gian 24 giờ, các command thay đổi dữ liệu. Không đọc đồng hồ, không chạm DOM hay storage |
| `src/copy` | Mọi chuỗi giao diện tiếng Việt, định dạng ngày giờ và các hàm ghép câu |
| `src/platform` | Lớp duy nhất chạm tới API trình duyệt: storage (IndexedDB, rồi localStorage, rồi bộ nhớ), đồng hồ, chia sẻ file, service worker |
| `src/store` | Store zustand giữ một document `AppData`, lưu tự động, sao lưu và khôi phục |
| `src/ui` | Component dùng chung, gồm `Tally` vẽ các nét gạch phiếu trên giấy ô li |
| `src/features` | Các màn hình: onboarding, Ngày, wizard thêm thói quen, sheet thói quen, Bản thân, Cài đặt, Về phương pháp |

Tài liệu thiết kế nằm trong `docs/`: `SPEC.md` là nguồn dữ liệu chuẩn (source of truth) cho sản phẩm và kỹ thuật, `ARCHITECTURE.md` giải thích phần storage và đường lên Capacitor, `BUILD.md` ghi cách chia module khi nhiều người cùng code.

## Dữ liệu và sao lưu

Dữ liệu chỉ nằm trong trình duyệt của máy đang dùng. Mỗi lần đổi máy hoặc đổi trình duyệt, người dùng chọn "Sao lưu ra tệp" ở máy cũ rồi "Khôi phục từ tệp" ở máy mới.

Trên iPhone, Safari và app thêm vào màn hình chính giữ dữ liệu riêng nên cần thêm Nếp vào màn hình chính trước khi bắt đầu. Trước mỗi lần nhập tệp, xoá toàn bộ hoặc nâng schema, app tự lưu một bản chụp trên máy và giữ 3 bản gần nhất cho mỗi loại.

## Đóng gói native bằng Capacitor

Các việc dưới đây chưa làm trong bản web:

1. Cài `@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`, `@capacitor/android` cùng các plugin app, haptics, share, filesystem, status-bar.
2. Tạo `capacitor.config.ts` với `webDir: 'dist'`, rồi chạy `npx cap add ios` và `npx cap add android`.
3. Viết adapter trong `src/platform/` cho storage dạng file (`Directory.Data`), rung, chia sẻ file và nút back của Android.
4. Đặt iOS deployment target là 16 và sinh icon, splash từ `public/icon.svg`.

Routing dùng hash và đường dẫn tài nguyên tương đối nên bản build chạy được dưới `capacitor://localhost` mà không cần cấu hình thêm.
