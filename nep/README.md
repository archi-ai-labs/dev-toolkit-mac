# Nếp

Nếp là web app chạy trên điện thoại, biến phương pháp trong sách Atomic Habits (James Clear) thành công cụ dùng hằng ngày. Người dùng kể lại một ngày bình thường của mình (Habits Scorecard), đánh giá từng việc, rồi gắn một thói quen nhỏ ngay sau một việc đã làm mỗi ngày (habit stacking). Mỗi lần làm thói quen được ghi thành một phiếu cho con người mà họ muốn trở thành.

Bản đầu tiên chỉ có giao diện web. Code đã tuân theo các ràng buộc để sau này đóng gói thành app native bằng Capacitor mà không phải viết lại.

## Chạy app

Cần Node 24 hoặc Node 26 trở lên, cùng npm 11.11 trở lên. Nên dùng Node 24.22.2 vì bản này có đủ các bản vá bảo mật của Node 24 đến 24.22.1, dù repo không bắt buộc bản này.

Với Node hoặc npm nằm ngoài các khoảng trên, `npm install`, `npm ci`, `npm update` và `npm run` dừng ở lỗi `EBADDEVENGINES` vì `package.json` khai báo `devEngines`. Riêng npm cũ hơn 10.9 không đọc `devEngines` và không báo gì, đồng thời bỏ qua `min-release-age` và `allow-git` trong `.npmrc`. Hãy kiểm tra `npm -v` trước khi cài gói, vì các quy định cài gói dưới đây chỉ có hiệu lực với npm 11.11 trở lên.

```bash
npm ci
```

`npm ci` cài đúng các phiên bản đã khoá trong `package-lock.json`, kể cả bản chưa đủ 14 ngày như vite 8.3.5 và rolldown 1.2.15 (đủ 14 ngày vào ngày 4/11/2026). Thiết lập `min-release-age=14` trong `.npmrc` chỉ ngăn `npm install` và `npm update` chọn release chưa đủ 14 ngày. `.npmrc` cũng tắt script `preinstall`, `install`, `postinstall` của gói và chặn gói lấy từ git.

Quy định cập nhật gói và ngoại lệ cho bản vá bảo mật nằm ở mục 1 của `docs/ARCHITECTURE.md`.

```bash
npm run dev
```

Dev server chỉ nghe ở `http://localhost:5173` nên máy khác trong mạng không mở được. Muốn thử trên điện thoại, chạy `npm run dev:lan` khi máy tính và điện thoại cùng một mạng Wi-Fi tin cậy, rồi mở `http://<ip-máy>:5173`. `npm run preview` và `npm run preview:lan` chia localhost và mạng LAN theo cùng cách cho bản build.

Kết nối của `dev:lan` là HTTP thường nên người cùng mạng đọc và sửa được trang. Người cùng mạng cũng đọc được mã nguồn của project qua dev server. Đường `/__open-in-editor`, nơi dev server mở file trong editor, chỉ nhận request từ chính máy tính nên máy khác trong mạng không mở được file nào.

Trên điện thoại, hãy chọn "Xem thử với dữ liệu mẫu" thay cho dữ liệu thật.

Origin `http://localhost:5173` dùng chung với mọi project Vite khác chạy ở cổng mặc định nên trang của project khác đọc được dữ liệu đã nhập ở đây. Lúc dev chỉ nên dùng dữ liệu mẫu.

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
| `build` | Plugin của Vite: chính sách CSP cho bản production (`csp.ts`) và lớp chặn `/__open-in-editor` của dev server (`devGuards.ts`) |
| `src/domain` | Logic thuần: kiểu dữ liệu, lịch, nhịp "không lỡ hai lần", chọn chỗ gắn, dòng thời gian 24 giờ, các command thay đổi dữ liệu. Không đọc đồng hồ, không chạm DOM hay storage |
| `src/copy` | Mọi chuỗi giao diện tiếng Việt, định dạng ngày giờ và các hàm ghép câu |
| `src/platform` | Lớp duy nhất chạm tới API trình duyệt: storage (IndexedDB, rồi localStorage, rồi bộ nhớ), đồng hồ, chia sẻ file, service worker |
| `src/store` | Store zustand giữ một document `AppData`, lưu tự động, sao lưu và khôi phục |
| `src/ui` | Component dùng chung, gồm `Tally` vẽ các nét gạch phiếu trên giấy ô li |
| `src/features` | Các màn hình: onboarding, Ngày, wizard thêm thói quen, sheet thói quen, Bản thân, Cài đặt, Về phương pháp |

Tài liệu thiết kế nằm trong `docs/`: `SPEC.md` là nguồn dữ liệu chuẩn (source of truth) cho sản phẩm và kỹ thuật, `ARCHITECTURE.md` giải thích phần storage và đường lên Capacitor, `BUILD.md` ghi cách chia module khi nhiều người cùng code.

## Dữ liệu và sao lưu

Dữ liệu chỉ nằm trong trình duyệt của máy đang dùng. Mỗi lần đổi máy hoặc đổi trình duyệt, người dùng chọn "Sao lưu ra tệp" ở máy cũ rồi "Khôi phục từ tệp" ở máy mới. Tệp sao lưu là văn bản JSON không mã hoá và không có mật khẩu nên ai có tệp cũng đọc được toàn bộ dữ liệu.

Trên iPhone, Safari và app thêm vào màn hình chính giữ dữ liệu riêng nên cần thêm Nếp vào màn hình chính trước khi bắt đầu. Trước mỗi lần nhập tệp hoặc nâng schema, app tự lưu một bản chụp trên máy và giữ 3 bản gần nhất cho mỗi loại. Khi máy hết chỗ cho bản chụp này, app không nhập tệp và giữ nguyên dữ liệu đang có.

"Xóa toàn bộ dữ liệu" xoá dữ liệu cùng mọi bản chụp, kể cả bản do lần mở app trước để lại trong localStorage, và không giữ bản sao nào trên máy. Lệnh xoá của IndexedDB hay localStorage không phải xoá an toàn: dữ liệu cũ có thể còn trên ổ đĩa đến khi trình duyệt dọn file.

App không gửi dữ liệu của người dùng ra khỏi máy. Trình duyệt vẫn hỏi host file `sw.js` để tìm bản cập nhật nên host biết thời điểm và địa chỉ IP của mỗi lần app được mở khi có mạng.

## Triển khai

Nếp phải chạy trên một origin riêng: subdomain riêng như `nep.<domain>` hoặc domain riêng do host cấp, không bao giờ là một đường dẫn trên origin dùng chung như `<user>.github.io/nep/`. IndexedDB, localStorage và service worker gắn với origin chứ không gắn với đường dẫn nên mọi trang khác trên origin dùng chung đọc và xoá được dữ liệu của người dùng. Không bật script hay analytics mà host chèn vào trang.

Bản build có chính sách Content-Security-Policy (CSP) trong `index.html`, do `build/csp.ts` sinh ra. Chính sách này chỉ cho chạy script của chính app và chặn mọi request tới origin khác. Header mà host phải gửi và bước kiểm tra sau mỗi lần deploy nằm ở mục 9 của `docs/ARCHITECTURE.md`.

Nếp deploy lên Netlify. `netlify.toml` khai báo lệnh build, thư mục `dist` và bản Node, còn `public/_headers` khai báo header. Header này chặn trang khác nhúng Nếp vào iframe, bật HSTS và đặt cache cho từng loại file. Trong trang quản trị Netlify, hãy để trống Snippet injection và tắt Netlify Drawer ở deploy preview vì cả hai đều chèn script vào `index.html`.

## Đóng gói native bằng Capacitor

Các việc dưới đây chưa làm trong bản web:

1. Cài `@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`, `@capacitor/android` cùng các plugin app, haptics, share, filesystem, status-bar.
2. Tạo `capacitor.config.ts` với `webDir: 'dist'`, rồi chạy `npx cap add ios` và `npx cap add android`.
3. Viết adapter trong `src/platform/` cho storage dạng file (`Directory.Data`), rung, chia sẻ file và nút back của Android.
4. Đặt iOS deployment target là 16 và sinh icon, splash từ `public/icon.svg`.
5. Chạy bản build trên iOS simulator và xem console có báo lỗi CSP không. Chỉ khi có lỗi mới thêm `capacitor://localhost` vào chính sách trong `build/csp.ts`.

Routing dùng hash và đường dẫn tài nguyên tương đối nên bản build chạy được dưới `capacitor://localhost` mà không cần cấu hình thêm.
