# Dev Buddy

*🇬🇧 [English](README.md) · 🇻🇳 Tiếng Việt*

*Trước bản 1.18 app tên là Dev Tools. Cập nhật sẽ tự đổi tên, giữ nguyên quyền, khoá và dữ liệu.*

[![Xem video 55 giây](devtools/media/dev-buddy-poster.jpg)](devtools/media/dev-buddy.mp4)

*▶ [Xem video 55 giây](devtools/media/dev-buddy.mp4).*

**Dev Buddy** là một app thanh menu macOS gom các việc vặt hằng ngày của dân lập trình:

- **Icon thanh menu:** xem nhanh CPU, RAM và hạn mức Claude; chuột phải để mở bảng điều khiển.
- **Trang công cụ**: JSON, timestamp, mã hoá/giải mã (Base64, URL, JWT), sinh dữ liệu, cổng đang mở, thông tin máy, bảng lệnh ⌘K và két cục bộ.
- **Kho bộ nhớ tạm** (⌘⇧V): giữ ⌘⇧ rồi bấm V để lùi về những gì đã chép, thả tay để dán.
- **⌘C hai lần**: giữ ⌘ và bấm C hai lần, một thẻ nhỏ cạnh con trỏ hiện thứ vừa chép, bản dịch hoặc giải mã ngay bên dưới. Bấm vào chữ để sửa trước khi dán. Bí mật chỉ hiện đầu, cuối và độ dài. Với địa chỉ IP hoặc link, thẻ nói đó là gì, của ai và đáng tin tới đâu, kèm lý do. Bấm ⌘C một lần thì chỉ chép. Không cần quyền nào.
- **Bảng vùng chọn** (⌃⇧T T, ban đầu tắt): bôi đen chữ ở bất kỳ đâu rồi dịch (Apple Translation chạy offline, hoặc Claude Haiku) hay giải mã.
- **Bộ gõ và secret** (Kho › Cài đặt): mở app nào thì về bộ gõ bạn dùng ở đó, tắt sẵn cho tới khi bạn bật. Dán key hay mật khẩu từ ⌘⇧V vào khung chat thì dán bản che; bấm `M` để lấy bản thật. ⌘V thường không tự che.
- **Tab NOW:** các bảng NOW, phiên Claude đang mở, hạn mức Claude, Cursor và Antigravity, lấy từ server NOW chạy trên máy trong [`now/`](now/README.vi.md).
- **Terminal** (Dev › Terminal, hoặc ⌃⌥` từ app bất kỳ): terminal nhẹ cho máy này và các server trong `~/.ssh/config`, hợp để xem log chạy nhiều. Một tab chia tới 16 màn, kéo thả để xếp, gõ một lần cho mọi màn. Kéo thả để chép file với server (SFTP, dùng key hoặc ssh-agent). Lưu được server riêng, nhóm màn và lệnh hay dùng.
- **Widget màn hình nền** hiện CPU và RAM.

## Cài đặt

Cần máy Mac chip Apple (M1 trở lên) và macOS 26 trở lên. Xem ở  › Giới thiệu máy Mac này.

1. **Mở Terminal:** bấm ⌘Space, gõ `Terminal`, bấm Return.
2. **Dán lệnh này rồi bấm Return:**

   ```bash
   curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
   ```

   Lệnh tải bản mới nhất, kiểm file, đặt **Dev Buddy** vào `~/Applications` rồi mở lên. Không cần Xcode, không hỏi mật khẩu. Xong thì Terminal ghi `Done. Dev Buddy … is open in the menu bar`.
3. **Tìm icon:** góc trên bên phải màn hình, trên thanh menu. Bảng Dev Buddy tự mở.
4. **Thử bốn việc:** lần đầu bảng mở ở **Bắt đầu** (góc trên bên phải đổi được Tiếng Việt, English). Việc nào cần quyền thì một thẻ nhỏ nói cần gì, vì sao, kèm một nút. **Hiện tất cả** đưa ra các trang còn lại.
5. **Bật nhân vật nổi** (tuỳ chọn): **Cài đặt › Thử nghiệm**.

Lệnh báo lỗi thì xem dòng cuối:

| Dòng cuối | Làm |
|---|---|
| `This Mac has an Intel chip` | Máy chip Intel chưa dùng được. |
| `macOS … is too old` | Cập nhật ở Cài đặt hệ thống › Cài đặt chung › Cập nhật phần mềm. |
| `GitHub could not be reached`, `The download stopped` | Kiểm mạng rồi chạy lại lệnh. |
| `The download is damaged` | Chạy lại lệnh. |

Đừng tải file zip bằng trình duyệt: app chưa được Apple notarize, nên macOS chặn bản đó tới khi bạn cho phép ở Cài đặt hệ thống › Quyền riêng tư & Bảo mật. Lệnh trên tự kiểm checksum và chữ ký bằng chứng chỉ của dự án.

Server NOW đi kèm app và đang tắt. Nó chạy tab AI, cổng AI, MCP và phần dịch bằng Claude Haiku, OpenRouter. Muốn bật ở Cài đặt › Chung thì máy cần [Node.js](https://nodejs.org) 18.10 trở lên.

## Dev Buddy đặt gì lên máy bạn

Cài đặt › Giới thiệu liệt kê đúng những gì đang có trên máy, kèm nút gỡ.

| Thành phần | Tên bạn có thể thấy | Khi nào có |
|---|---|---|
| App và widget | Dev Buddy trong `~/Applications`; DevTools trong Activity Monitor | Lúc cài |
| Server NOW | Dev Tools NOW Server trong Mục đăng nhập; `node` trong Activity Monitor; LaunchAgent `io.github.archi-ai-labs.now-dash` | Khi bạn bật |
| Đo sức khoẻ máy | Dev Tools Mac Health trong Mục đăng nhập; LaunchAgent `local.devtools.mac-health`, lệnh `mac-health` trong `~/.local/bin`, log trong `~/Library/Logs` | Khi bạn bật đo tự động |
| Dữ liệu | `~/Library/Application Support/Dev Tools`, `~/.now-dashboard` | Trong lúc dùng |
| Khoá API và mục Két bí mật | Mục Keychain có tên bắt đầu bằng “Dev Tools” | Khi bạn lưu |

macOS báo “can run in the background” một lần cho mỗi dịch vụ, lúc bạn bật nó.

Mỗi ngày một lần, và mỗi khi bạn bấm **Kiểm tra cập nhật**, bản tải về hỏi GitHub danh sách bản phát hành. Không gửi gì về máy bạn. Khi cập nhật, bản trước được giữ ở `~/Library/Application Support/Dev Tools/Previous version`.

## Lần chạy đầu

Bảng tự mở ở **Bắt đầu**: bốn việc để thử, bên cạnh chỉ có các trang cơ bản. **Hiện tất cả** ở cuối cột trái đưa ra phần còn lại; Cài đặt › Chung có cả công tắc này lẫn nút xem lại phần bắt đầu. "Mở cùng macOS" cũng ở đó.

Lúc mở app không hỏi quyền nào. Bấm vào thứ cần quyền thì mới có thẻ hỏi, và thẻ nói rõ chưa cho phép thì vẫn làm được gì:

- **Trợ năng:** tự dán và đọc chữ đang bôi đen. macOS 27.0 đến 27.2 gọi là “Điều khiển thiết bị và truy cập dữ liệu”, từ 27.3 là “Ghi đè biện pháp bảo vệ hệ thống & ứng dụng”. Từ 27.3 bạn tự thêm Dev Buddy bằng nút **+** và macOS hiện cảnh báo đỏ, vì quyền này bao trùm cả máy; thẻ chỉ từng bước. “Chọn ứng dụng” thì chưa đủ để dán. Quyền bạn cho từ trước vẫn dùng được.
- **Ghi màn hình:** chỉ khi bạn bật giao việc cho [nhân vật nổi](#nhân-vật-nổi-thử-nghiệm). Không phần nào khác dùng quyền này.
- **Micro và Nhận dạng giọng nói:** chỉ khi bạn nói với nhân vật nổi, hỏi lần đầu bạn bấm nút micro, giữ phím nói hoặc bật nói chuyện qua lại. Gọi thoại cũng dùng Micro.
- **Tự động hoá (Finder):** biết bạn đang chọn file nào khi bấm phím tắt gửi file, hỏi lần đầu bạn dùng.
- **Thông báo:** phiên Claude đang chờ bạn, hoặc cảnh báo sức khoẻ máy. Mỗi loại có công tắc riêng.

Khi còn thiếu quyền, nút Cài đặt hiện số quyền chưa cấp.

- **Dịch bằng Claude Haiku** cần API key Anthropic của bạn. Nhập ở Dev Buddy › Kho › Cài đặt; key được cất trong Keychain của macOS, không bao giờ nằm trong file. Chỉ đoạn chữ bạn bôi đen được gửi lên Anthropic. Bộ dịch Apple Translation chạy offline, không cần key.
- **Ngôn ngữ:** tiếng Việt nếu máy đang để tiếng Việt, không thì tiếng Anh; đổi ngay ở trang Bắt đầu hoặc Settings › Language.

## Mở, thoát, tắt hẳn

| Muốn | Làm |
|---|---|
| Mở lại sau khi thoát | ⌘Space, gõ Dev Buddy, bấm Return |
| Hiện bảng khi app đang chạy | Bấm icon trên thanh menu |
| Thoát | Cài đặt › Chung › Thoát Dev Buddy, hoặc chuột phải icon. Server NOW và phần đo sức khoẻ máy vẫn chạy. |
| Gỡ khỏi máy | Cài đặt › Giới thiệu › Gỡ Dev Buddy…. App vào Thùng rác, các dịch vụ bị gỡ; dữ liệu và khoá được giữ lại. |
| Tắt hẳn mọi thứ | Cài đặt › Chung › Tắt hẳn…. NOW và phần đo sức khoẻ cũng dừng, khởi động lại máy cũng không tự chạy, cho tới khi bạn mở lại Dev Buddy. |

## Phím tắt

| Phím | Tác dụng |
|---|---|
| ⌃⌥T | Mở Dev Buddy (ban đầu tắt: Cài đặt › Phím tắt) |
| ⌘K | Bảng lệnh (trong Dev Buddy) |
| ⌘⇧V | Kho bộ nhớ tạm: giữ ⌘⇧, bấm V để lùi, thả tay để dán |
| ⌘C C | Chép, và một thẻ nhỏ cạnh con trỏ hiện thứ vừa chép, kèm bản dịch hoặc giải mã |
| ⌃⇧T T | Dịch hoặc giải mã đoạn chữ đang bôi đen (ban đầu tắt: Cài đặt › Phím tắt) |

## Cập nhật

Cài đặt › Giới thiệu luôn cho biết: đang dùng bản mới nhất, có bản mới, hay vì sao chưa hỏi được GitHub. Nút **Kiểm tra cập nhật** nằm ở đó và trong menu chuột phải, bấm là hỏi GitHub ngay. Có bản mới thì Dev Buddy cũng gửi một thông báo.

Chỉ khi bạn bấm **Tải và cài** thì Dev Buddy mới tải. Bạn thấy đã tải tới đâu và huỷ được. File được kiểm tra, rồi Dev Buddy đóng, mở lại bằng bản mới và cho biết có gì mới. Nếu terminal đang chạy chương trình hay kết nối, đang chép file hoặc đang chia sẻ cổng thì app hỏi trước. Nếu bản mới không mở được, bản trước tự quay lại; bản mở được rồi mới treo thì app không nhận ra.

Chạy lại lệnh cài cũng cập nhật được. Các bản trước 1.4.0 cập nhật qua Terminal.

## Build từ mã nguồn

| | |
|---|---|
| Xcode | Xcode đầy đủ, không chỉ Command Line Tools: bản build gọi `xcodebuild` và `appintentsmetadataprocessor`. Mở Xcode một lần để đồng ý giấy phép. |
| Node.js | 18.10 trở lên, cho server NOW. Cài bằng nvm hay Homebrew đều được. |
| Rust | Cho server NOW, đang chuyển dần từ Node sang Rust: cài từ [rustup.rs](https://rustup.rs). Không tải thư viện ngoài nào. |
| Python 3 | Bản đi kèm Xcode là đủ. |

```bash
git clone https://github.com/archi-ai-labs/dev-toolkit-mac.git ~/Projects/dev-toolkit-mac && ~/Projects/dev-toolkit-mac/install.sh
```

`install.sh` liệt kê thứ còn thiếu, rồi build app, cài vào `~/Applications` và mở lên. Cập nhật: `git pull && ./install.sh`. Với app tự build, **Kiểm tra cập nhật** chỉ cho biết bản phát hành mới nhất chứ không thay app.

- Để nguyên thư mục này tại chỗ. Server NOW chạy từ đó, nên dời đi thì chạy lại `install.sh`.
- Trình cài thêm một chứng chỉ tự ký, “Dev Tools local signing”, vào keychain đăng nhập. Nó chỉ nằm trên máy bạn, giúp macOS nhớ quyền Trợ năng sau mỗi lần build.
- Muốn cổng khác: `NOW_PORT=4500 ./install.sh`.
- Chuyển qua lại giữa bản build và bản tải về thì chữ ký đổi: cấp lại quyền Trợ năng một lần.

Muốn tạo bản tải về thì chạy [`devtools/macos/package.sh`](devtools/macos/package.sh). Nó ghi file zip và checksum vào `build/`, rồi in lệnh phát hành.

Trước khi phát hành, đo CPU của app lúc chỉ chạy nền, bảng đang đóng: lấy số sau trừ số trước, chia cho 120 giây. Mục tiêu là dưới 1% một nhân; quá 2% thì tìm nguyên nhân trước đã. Để so sánh, bản 1.30.20 trên M1 Max tốn 1,0% khi không ai dùng máy và 1,7% khi đang dùng.

```bash
P=$(pgrep -f "Dev Buddy.app/Contents/MacOS/DevTools"); ps -o time= -p $P; sleep 120; ps -o time= -p $P
```

Chạy lại `build.sh` sau mỗi lần sửa mã Swift, `devtools/index.html` hay `now/public/styles.css`. Server NOW đọc file của nó trực tiếp; chỉ cần khởi động lại khi sửa `now/src`:

```bash
launchctl kickstart -k gui/$(id -u)/io.github.archi-ai-labs.now-dash
```

## Cổng AI

NOW cũng nhận lời gọi AI trên cùng cổng (`127.0.0.1:4400`), theo hai kiểu:

| Kiểu | Base URL | Đường | Model |
|---|---|---|---|
| OpenAI | `http://127.0.0.1:4400/v1` | `/chat/completions`, `/embeddings` | mọi nguồn; riêng embeddings không có ở Claude |
| Anthropic | `http://127.0.0.1:4400` | `/v1/messages`, `/v1/messages/count_tokens` | chỉ Claude |

Với SDK của Anthropic, đặt base URL và một khóa bất kỳ: cổng tự gắn khóa của nó.

```js
const client = new Anthropic({ baseURL: 'http://127.0.0.1:4400', apiKey: 'unused' });
```

- **`/v1/messages` chuyển nguyên vẹn mọi thứ** — tool, ảnh, thinking, cache, header beta. Chỉ khóa và tên model được thay. Gọi Claude thì nên dùng đường này.
- **Claude qua `/v1/chat/completions` thì được dịch**: chữ, ảnh, tool, kết quả theo `json_schema`, `reasoning_effort`, `stop`. Thứ Claude không làm được nhận 400 kèm tên trường, ví dụ `temperature` khác 1.
- **Câu trả lời hỏng không bao giờ trông như đã trọn.** Claude lỗi hay bị ngắt giữa stream thì mẩu cuối có `finish_reason: "error"` cùng `error`, và không có `[DONE]`. Ở dạng gốc của nguồn thì kết nối đứt, như khi không có cổng.
- **Giới hạn**: nguồn được im tối đa 10 phút khi stream, 60 phút khi trả lời một cục, còn cả câu trả lời dài bao lâu cũng được. Một yêu cầu tối đa 128 MiB. Bên gọi ngắt kết nối thì nguồn cũng dừng.
- **Cổng không tự thử lại.** `retry-after`, header giới hạn lượt gọi và mã yêu cầu được chuyển về để SDK của bên gọi tự quyết.
- **Chỉ trả lời model đã khai.** Muốn dùng model Claude khác thì thêm vào `ai.json`. `models` của một nguồn thay cả danh sách có sẵn, nên ghi lại cả những model muốn giữ.

Cổng chỉ trả lời chương trình trên máy này và trang của chính nó. Yêu cầu từ trang web ở nơi khác, hoặc tới bằng tên miền khác, nhận 403. Khi một nguồn đổi địa chỉ, khóa đang giữ trong bộ nhớ cho nguồn đó bị quên.

Mỗi nguồn thuộc một trong hai kiểu:

- **key** — OpenRouter (`OPENROUTER_API_KEY`, model `openrouter/free`), Groq (`GROQ_API_KEY`, model `openai/gpt-oss-120b`, `openai/gpt-oss-20b`, `qwen/qwen3.8-27b`) và Claude (`ANTHROPIC_API_KEY`, model `claude-haiku-5-5`). Khi dịch từ Dev Buddy, app còn đưa khóa trong Keychain vào bộ nhớ của cổng. Khóa không ghi ra file. Groq là một cổng trên cửa này; bản dịch của Clip vẫn là Apple, Haiku và OpenRouter.
- **local** — không khóa. Trên popover node này tên là **Ollama local**, nói với `http://127.0.0.1:11434/v1`. Gọi model dạng `local/<tên>` (tên model Ollama đã có). **oMLX** là nguồn thứ hai, gọi dạng `omlx/<tên>`: cổng đọc từ `~/.omlx/settings.json`, không có thì `8000`. Địa chỉ ghi trong `ai.json` luôn thắng.

`GET /v1/models` liệt kê model kèm năng lực gắn trước: `language`, `image`, hoặc `video`. Lọc bằng `?capability=image`. Chưa gắn model ảnh hay video nào cho tới khi bạn khai id upstream.

Trên popover, mục Cổng AI có hai cột: node bên trái, cổng bên phải. Kéo node vào cổng, hoặc bấm Cắm vào cổng. Node thiếu khóa có nút Nhập khóa…. Nút Thêm node… tạo một cổng mới. File `~/.now-dashboard/ai.json` vẫn dùng được; dạng nằm ở [`now/ai.example.json`](now/ai.example.json): `mode` là `key` hoặc `local`, `adapter` là `openai` (mọi cổng hiểu chat OpenAI) hoặc `anthropic`. Bản dịch Haiku và OpenRouter của Clip đi qua cổng này. Apple Translation vẫn chạy trên máy.

## Nhân vật nổi (thử nghiệm)

Một nhân vật nhỏ nổi trên các cửa sổ. Chọn một trong mười hai nhân vật, màu và AI trả lời (không dùng AI, Claude Code hay Antigravity bằng gói của bạn, Claude, Groq hay OpenRouter bằng khoá API, hoặc mô hình trên máy này) ở **Cài đặt › Thử nghiệm**, hoặc ngay trong khung chat: bấm vào hình nhân vật để đổi, bấm nút dưới ô gõ để đổi AI. Lúc nghĩ, nó mở sách tra cứu hoặc gãi đầu. Mắt nó nhìn theo chuột, và bạn trò chuyện được với nó. Nhấc lên kéo đi thì nó đong đưa, vung tay đạp chân. Có ba cỡ: to, vừa và nhỏ, và ba giao diện cho các cửa sổ của nó: **Kính lỏng** (trong suốt), **Gọn** (tối, gọn, dùng bàn phím là chính) và **Bạn đồng hành** (sáng, ấm). Bấm chuột phải vào nhân vật, hoặc bấm ⋯ trong khung chat, để mở bảng nhỏ có mọi tuỳ chọn; trong bảng dùng được phím mũi tên, Return và Esc, và ở giao diện Gọn thì gõ vài chữ để tìm tuỳ chọn. Đây là ý tưởng đang thử: **mặc định tắt**, bạn bật tắt ở **Cài đặt › Thử nghiệm** hoặc trong bảng chuột phải. Tắt rồi thì không còn gì chạy.

| Phần | Cần gì | Gửi gì ra ngoài |
|---|---|---|
| Nhân vật | không cần gì | không gửi gì |
| Dải thông tin và lời nhắc | không cần gì | không gửi gì |
| Thời tiết, tin tức, theo dõi (ba công tắc, đều tắt sẵn) | không cần gì: không khoá, không tài khoản, không xin quyền vị trí | toạ độ thành phố của bạn (và tên thành phố bạn gõ) tới Open-Meteo; từ bạn theo dõi tới Google News; trang báo, nguồn RSS và GitHub chỉ thấy một lượt tải bình thường. Khi bật thời tiết, phần “tình hình máy” trong chat cũng gửi kèm thời tiết và tên thành phố tới AI bạn chọn |
| Lời hẹn, hẹn giờ tập trung, lệnh chạy xong, cổng đang canh, thứ bạn chép hay thả lên nhân vật | không cần gì | không gửi gì; chữ bạn thả lên được đọc trên máy này, và chỉ nút **Hỏi trong chat** mới đưa chữ vào ô gõ, bạn vẫn phải bấm Return |
| Ngồi trên cửa sổ đang dùng (chỉ ở mức Năng nổ, có công tắc riêng) | không cần gì: nó đọc vị trí cửa sổ, không đọc nội dung | không gửi gì |
| Trò chuyện ngoại tuyến (mặc định) | không cần gì | không gửi gì: nó trả lời câu đơn giản về máy (CPU, RAM, pin, ổ đĩa, mạng, cổng, app đang mở, giờ) bằng số liệu của chính máy |
| Trò chuyện qua công cụ AI trên máy (Claude Code, Antigravity; Cursor và Codex sau) | công cụ đã cài và bạn tự đăng nhập | chữ bạn gõ, các lượt trước, lời dặn và điều nó nhớ về bạn, và (cùng công tắc) số liệu máy, qua công cụ đó, tới công ty của nó, tính vào gói của bạn |
| Trò chuyện bằng khoá API (Claude, Groq, OpenRouter) | một khoá API bạn chọn trong Két | chữ bạn gõ, lời dặn và điều nó nhớ về bạn, và (có công tắc, mặc định bật) số liệu máy, tên các phiên Claude đang chờ và, với Claude, những gì nó tra trong Dev Buddy, tới công ty đó |
| Nói thay vì gõ | quyền Micro và Nhận dạng giọng nói, hỏi lần đầu bạn dùng | âm thanh, tới Apple, trừ khi macOS chuyển được ngôn ngữ của bạn thành chữ ngay trên máy |
| Nói chuyện qua lại | hai quyền như trên; bộ giọng đọc nếu muốn giọng Việt hay | tiếng bạn nói, như trên, và chỉ lúc bạn đang nói. Lời của bạn **tự gửi** khi bạn ngừng: tới model trên máy này nếu có, không thì tới AI bạn chọn trong chat |
| Trò chuyện bằng AI trên máy | [Ollama](https://ollama.com/download) hoặc [oMLX](https://github.com/jundot/omlx) và một model, hoặc máy chủ chuẩn OpenAI ở `localhost`, không cần khoá | không gửi gì |
| Giao việc (công tắc riêng, cũng mặc định tắt) | quyền Ghi màn hình và Trợ năng | việc bạn giao và ảnh màn hình lúc làm, tới Anthropic |

Hai phần thêm có công tắc riêng, ở **Cài đặt › Thử nghiệm** và trong bảng chuột phải:

- **Dải thông tin** cạnh nhân vật: chọn tối đa 4 mục trong giờ, CPU, RAM, pin, mạng, ổ đĩa trống, hạn mức Claude, phiên Claude chờ bạn, thời tiết; hiện dạng một dòng, bảng nhỏ hoặc số to. Bấm vào số để mở trang của nó.
- **Lời nhắc** bằng bong bóng thoại, không phát tiếng: phiên Claude chờ bạn, hạn mức Claude sắp cạn sớm, cảnh báo Sức khoẻ máy hoặc máy sắp hết bộ nhớ, tới lúc nghỉ giải lao. Không muốn loại nào thì tắt loại đó. Nó đợi khi bạn rời máy hoặc khi đang trả lời, và cách nhau bao lâu tuỳ mức năng nổ (bên dưới), trừ phiên Claude. Mỗi lời nhắc tự tắt sau 10 giây.

**Mức năng nổ** quyết định nhân vật tự làm bao nhiêu, để nó là bạn đồng hành chứ không làm phiền. Chọn ở **Cài đặt › Thử nghiệm** hoặc bảng chuột phải (**Mức năng nổ ›**):

| | Tự làm những gì | Tối đa |
|---|---|---|
| **Im lặng** | không gì cả: chỉ việc bạn nhờ và việc cần bạn | — |
| **Vừa phải** (mặc định) | thêm hạn mức, sức khoẻ máy, nghỉ giải lao (làm liền 50 phút không rời máy 5 phút thì nó hít xà vài cái, uống cốc nước và rủ bạn làm theo), dấu nhỏ khi bạn chép thứ giải mã được, nét mặt theo tình trạng máy, mũ ngày lễ | 4 lần mỗi giờ, cách nhau 10 phút |
| **Năng nổ** | thêm đi dạo: bước chân đi một đoạn dọc đáy màn hình rồi quay về, dải thông số đứng yên chỗ cũ (lần đầu khoảng 30 giây sau khi chọn Năng nổ, sau đó 3–5 phút một lần; chỉ khi nó đứng ở đáy màn hình, không đi khi khung chat đang mở), ngồi trên cửa sổ đang dùng, vài lời về thứ bạn vừa chép, buồn ngủ khi khuya | 8 lần mỗi giờ, cách nhau 5 phút |

Ở mức nào nó cũng đến khi bạn nhờ: lời hẹn bạn đặt, hết giờ tập trung, lệnh đã chạy xong, thứ bạn thả lên nó. Việc cần bạn cũng vậy: phiên Claude đang chờ, máy sắp hết bộ nhớ, cổng bạn canh. Mức nào cũng thế, nó chờ khi bạn đang gõ, vắng mặt, đang gọi hay trình chiếu; mỗi lúc chỉ một bong bóng, nhiều tin cùng loại gộp làm một ("3 lệnh đã chạy xong"). Đóng một loại ba lần liền thì nó im về loại đó tới mai; bật lại trong Cài đặt. Tin bạn không kịp thấy thì lần sau loại đó chờ lâu hơn.

- **Lời hẹn:** trong khung chat, gõ "nhắc tôi lúc 15:30 gọi Lan", "nhắc tôi 20 phút nữa đứng dậy" hay "remind me at 3pm": câu bắt đầu bằng "nhắc tôi" hoặc "remind me" và có giờ. Nó trả lời ngay trên máy, không qua model. Lời hẹn của hôm nay nằm cùng thói quen trên thẻ nhỏ cạnh khung chat, xếp theo giờ: xong việc nào thì bấm việc đó. Xoá lời hẹn trong bảng chuột phải (**Lời hẹn ›**). Lời hẹn bị lỡ lúc máy ngủ sẽ đến sau, ghi rõ giờ hẹn.
- **Tập trung 25 phút** và **Im lặng 1 giờ** (hoặc tới sáng mai) trong bảng chuột phải.
- **Lệnh chạy xong:** thêm `; open -g "devtools://buddy/done?code=$?&title=npm%20test"` vào cuối lệnh chạy lâu trong Terminal. Dev Buddy vẫn ở phía sau; nó chỉ báo lệnh có lỗi hay không.
- **Thời tiết, tin tức và theo dõi:** bật từng phần trong bảng chuột phải (**Thời tiết, tin, theo dõi ›**); dòng ngay dưới mỗi công tắc là chỗ xem. Bật Theo dõi thì nó hỏi muốn theo dõi gì: bấm một ví dụ hoặc gõ chủ đề. Hỏi "thời tiết hôm nay", "có tin gì", hoặc gõ `/weather Huế`, `/news`, `/follow giá vàng`, `/follow https://…/feed.xml`, `/follow cloudflare/cloudflared` (bản phát hành); `/follow stop …` để bỏ. App tự đọc, không qua AI, và tiêu đề tin không bao giờ gửi cho AI. Thời tiết đọc 30 phút một lần, mục theo dõi mỗi giờ, chỉ khi thấy được nhân vật. Báo sắp mưa tối đa một lần mỗi ngày; tin mới gom thành một lời báo, cách nhau ít nhất 3 giờ. Thành phố đoán từ múi giờ cho tới khi bạn chọn; dự báo chỉ gần đúng.
- **Cổng cần canh:** ghi tối đa 8 cổng trong Cài đặt, nó báo khi server ở cổng đó bật hay tắt.
- **Thứ bạn chép:** JWT, timestamp, JSON, Base64… có dấu nhỏ để bấm giải mã; log lỗi có nút **Hỏi trong chat**. Nó không bao giờ hiện thứ bạn đã chép, và im khi Dev Buddy đang ở phía trước.
- **Thả đồ lên nhân vật:** chữ để giải mã, dịch hay hỏi; ảnh để đọc chữ trong ảnh (trên máy, bằng Vision); file để lấy SHA-256.
- **Xoa đầu** bằng cách rê chuột qua lại trên đầu nó, nó sẽ vui.

Những gì cuộc trò chuyện biết, mỗi phần có chỗ chỉnh riêng ở **Cài đặt › Thử nghiệm**:

- **Tình hình máy:** hỏi "Máy đang thế nào?" thì nó trả lời theo số liệu Dev Buddy đang đo, không đoán số. Với Claude, khi câu hỏi cần, nó còn tra thêm trong Dev Buddy: các cổng và dự án git của chúng, tiến trình đang ngốn máy, mạng, ổ đĩa, app đang mở, và tên file trong thư mục nhà (Spotlight). Mỗi lần tra hiện thành một bước trên câu trả lời, kèm tóm tắt suy nghĩ; bấm vào bước để xem đúng những gì đã gửi đi. Dòng lệnh, lịch sử chép và Két không bao giờ bị gửi. File được gửi dưới dạng đường dẫn tính từ thư mục nhà (`~/…`), và lần tra mạng gửi địa chỉ IP trong mạng, router và DNS của máy.
- **Nút dưới câu trả lời:** nó có thể đề xuất mở một app, một trang của Dev Buddy, một link https, hoặc mở hay hiện một file trong thư mục nhà. Nút ghi rõ sẽ mở gì, và bạn bấm thì mới chạy. Chương trình, script và mọi thứ trong `~/Library` không bao giờ được mở.
- **Cuộc trò chuyện mới:** nút bút chì ở đầu khung chat mở trang mới; bấm Hoàn tác trong 8 giây để lấy lại cuộc cũ.
- **Lời dặn** gửi kèm mọi câu trả lời, và **điều nó nhớ về bạn**: nó chỉ nhớ khi bạn bảo rồi bấm Nhớ, và bạn xoá từng điều trong Cài đặt.
- **Đổi cài đặt của chính nó:** bảo "thu nhỏ bạn lại" thì một nút hiện dưới câu trả lời. Bạn bấm thì mới đổi, và cách này chỉ đổi được cỡ, nhân vật, giao diện, dải số và lời nhắc.
- **Giữ cuộc trò chuyện** trên máy này giữa các lần mở (`~/Library/Application Support/Dev Tools/buddy-chat.json`); tắt đi là xoá phần đã lưu.
- **Chọn AI ngay trong chat:** nút dưới ô gõ (AI, mô hình, mức suy nghĩ), hoặc nói luôn: "dùng groq", "kết nối AI". Lệnh: `/new`, `/clear`, `/task`, `/ai`, `/model`, `/offline`, `/weather`, `/news`, `/follow`, `/help`. `/ai other localhost:1234 qwen3` thêm một máy chủ chuẩn OpenAI.
- **Im lặng thì lim dim:** ở mức năng nổ Im lặng, nhân vật không nhún, mắt lim dim, chỉ thở chậm, đứng yên 30 giây là ngủ.
- **Tập trung có đồng hồ:** chuột phải › Tập trung, chọn 15, 25, 45 phút hoặc 1 giờ, hoặc gõ `/focus 40` trong chat. Đồng hồ đếm ngược hiện cạnh nhân vật; bấm vào để dừng. `/focus stop` cũng dừng.
- **Nhún lúc rảnh:** đứng yên thì nhân vật thở nhẹ và cứ khoảng 7 giây nhún hai cái. Không nhún khi ngủ, khi bị cầm hay khi bật Giảm chuyển động.
- **Báo pin yếu:** khi bật nhắc "Sức khoẻ máy", nhân vật nhắc cắm sạc lúc pin còn 10% và nhắc lại lúc 5%, kể cả khi bạn đang gõ. Cắm sạc thì im.
- **Dòng chỉ hiện khi cao:** ở Cài đặt › Thử nghiệm › Dải số liệu, đặt CPU, RAM, Pin, Ổ đĩa hay Claude thành "Chỉ hiện khi số cao". Dòng đó tắt khi máy ổn, bật khi số cao quá 10 giây, tắt lại sau 1 phút khi đã ổn. Dòng đang có chuyện ghi rõ chuyện gì và nên làm gì; RAM tính là cao khi macOS báo thiếu bộ nhớ.
- **Dùng Cổng AI của Dev Buddy:** nhân vật nói với cổng `127.0.0.1:4400` và chọn được mọi model đã cắm ở tab Cổng AI, dùng khoá cổng đang giữ. OpenRouter và Groq dùng khoá riêng thì chọn được từng model; danh sách OpenRouter có ô tìm và ghi "miễn phí".
- **Công cụ AI chạy bị khoá:** Dev Buddy mở bản công cụ của chính bạn, trong một thư mục trống, tắt công cụ hoặc chỉ cho đọc (Claude Code không công cụ, Antigravity chế độ plan). Nó không đọc, không giữ thông tin đăng nhập của công cụ; nút **Đăng nhập** mở lệnh đăng nhập của chính công cụ trong Terminal. Lần đầu, macOS có thể hỏi công cụ có được dùng mục Keychain của nó không.
- **Khoá dán vào chat** không được gửi hay lưu: hãy cất vào Két.
- **Câu soạn sẵn** trên ô gõ: bấm một cái là hỏi. Tự viết câu của bạn trong Cài đặt.
- **Nói thay vì gõ:** bấm nút micro, hoặc giữ Control-Option-V ở bất cứ đâu. Chữ hiện vào ô gõ, bạn bấm Return thì mới gửi. Nó thôi nghe sau một phút.
- **Nói chuyện qua lại:** bấm nút sóng âm cạnh micro. Bạn nói, nhân vật trả lời thành tiếng rồi nghe tiếp, giữa chừng không phải bấm gì. Ở đây mỗi câu tự gửi khi bạn ngừng nói; lần đầu, và mỗi khi nơi nhận thay đổi, nó nói rõ ai nhận lời và âm thanh đi đâu. Có model trên máy thì model đó trả lời (miễn phí, lời không rời máy); bấm vào tên model để dùng AI của chat, khi đó tính vào gói hoặc khoá của bạn. Nói chen vào là nó im. Việc cần duyệt vẫn phải bấm nút: lúc chờ thì micro tắt, nói “ừ” không tính; giao việc thì về lại chat cùng kế hoạch. **Dừng**, Esc, đóng cửa sổ, có cuộc gọi, khoá màn hình, máy ngủ, hoặc một phút im lặng là micro tắt ngay. Nó không bao giờ tự bật. Tiếng tivi hay người bên cạnh có thể bị nhận nhầm là bạn.

Muốn trò chuyện bằng AI trên máy thì mở Ollama, tải một model (ví dụ `ollama pull gemma3:4b`, khoảng 3 GB), rồi chọn nó trong danh sách model. Nhân vật tự tìm thấy ở `127.0.0.1:11434`. Model cloud của Ollama không hiện trong danh sách, vì chúng gửi chữ bạn gõ tới máy chủ của họ. [oMLX](https://github.com/jundot/omlx) dùng được song song: model trò chuyện của nó nằm chung danh sách, mỗi model ghi rõ thuộc app nào, nên trùng tên cũng không lẫn. Nhân vật chỉ đọc hai thứ trong `~/.omlx/settings.json`: cổng, và oMLX có chia việc cho máy Mac khác không; nếu có thì nhân vật không dùng, vì chữ bạn gõ có thể rời máy. Muốn dùng địa chỉ khác trên máy này: `defaults write local.devtools.menubar buddy.omlx.address http://127.0.0.1:9000`. Nếu oMLX được đặt để hỏi khoá thì lưu khoá vào Két, tên có chữ `OMLX`. Khi đổi từ AI trên máy sang Claude hay OpenRouter, đoạn trò chuyện trước đó không bị gửi theo. AI trên máy chỉ trò chuyện được; giao việc cần Claude.

Giao việc ngay trong khung chat: cứ nói việc cần làm ("Mở thư mục Tải về"), nhân vật tự phân biệt việc với câu hỏi, hoặc gõ `/task` ở đầu. Tên model ở đầu khung chat dùng để đổi AI và model. Việc này dùng khoá Anthropic của bạn và tính tiền vào đó. Luật nằm trong code, không chỉ trong lời dặn AI (`devtools/macos/Buddy/BuddyGuard.swift` và `BuddyAgent.swift`):

- Nó đưa kế hoạch đánh số kèm các app cần dùng, bạn duyệt rồi mới làm. Trước khi duyệt, và trong lúc chờ bạn trả lời, nó không chụp được màn hình.
- Nó hỏi lại khi một bước hỏng hai lần hoặc cần app ngoài kế hoạch; hai điều này do code chặn. Nó cũng được dặn phải hỏi khi cần đổi các bước, nhưng chỗ này chỉ AI tự nhận ra được.
- Nó không bao giờ đụng vào trình quản lý mật khẩu, Keychain Access, terminal, trình soạn script, hộp hỏi mật khẩu của macOS, ô mật khẩu và chính Dev Buddy. Các app đó cũng không có trong ảnh chụp.
- Nó hỏi trước những nút gửi, mua, xoá, cho phép, và những nút nó không đọc được tên. Nó xét theo tên nút, nên nút đặt tên gây hiểu nhầm vẫn có thể lọt: hãy để mắt khi nó làm.
- Nó dừng sau 30 thao tác hoặc 5 phút làm việc; nhìn màn hình không tính là thao tác, và đồng hồ dừng lại trong lúc nó chờ bạn. Bấm Esc là dừng ngay.
- Bạn luôn được ưu tiên: nhích chuột thì nó đợi; bấm, gõ hay cuộn thì nó dừng tay và hỏi rồi mới làm tiếp.

## Gỡ cài đặt

```bash
pkill -x DevTools; rm -rf ~/Applications/"Dev Buddy.app" ~/Applications/"Dev Tools.app"
```

```bash
launchctl bootout gui/$(id -u)/io.github.archi-ai-labs.now-dash; rm -f ~/Library/LaunchAgents/io.github.archi-ai-labs.now-dash.plist
```

Nếu đã tạo chứng chỉ ký, xoá "dev-toolkit-mac local signing" trong Keychain Access › login. API key là mục "local.clipstack" trong cùng keychain.

## Gỡ rối

- **Không tìm thấy `xcodebuild` hay `appintentsmetadataprocessor`:** cài Xcode đầy đủ, rồi chạy `sudo xcode-select -s /Applications/Xcode.app`.
- **Build dừng ở bước test:** có test hỏng, output ghi rõ ca nào. App đang cài chưa bị đụng tới.
- **Tab NOW trống:** kiểm tra server bằng `curl -s localhost:4400 >/dev/null && echo up`. Server không chạy thì bật ở Cài đặt › Chung. Vẫn không lên thì gõ `now/bin/install-service`; script này tự tìm Node của nvm.
- **Tự dán ngừng chạy sau khi build lại:** bạn đang build không có chứng chỉ ký. Chạy `make-cert.sh`, build lại, rồi cấp quyền Trợ năng lần cuối.

## Thẻ của link vừa chép hỏi những đâu

Khi bạn bấm `⌘C C` trên địa chỉ IP hoặc link, Dev Buddy chỉ gửi địa chỉ đó hoặc tên miền chính, không bao giờ gửi cả link, và chỉ tự hỏi khi bật **Tự tra cứu địa chỉ IP và link** trong Cài đặt; tắt thì chờ bạn bấm. Quad9 và những nơi được hỏi qua Quad9 chỉ được hỏi khi bạn đã bật **Hỏi Quad9 về trang bị báo xấu** ở đó. Không cần tài khoản hay khoá; câu trả lời chỉ nằm trong bộ nhớ.

| Hỏi ai | Họ nhận được | Để biết |
|---|---|---|
| DNS máy đang dùng | tên miền chính, hoặc địa chỉ IP | địa chỉ, tên máy, máy chủ DNS và email |
| Sổ đăng ký công khai (RDAP), tìm qua danh sách của IANA | tên miền chính, hoặc địa chỉ IP | của ai, từ khi nào, tới khi nào, có bị đình chỉ không |
| [Quad9](https://quad9.net), có mã hoá, ban đầu tắt | tên miền chính | có bị báo lừa đảo hoặc mã độc không |
| [Team Cymru](https://team-cymru.com/ip-asn-mapping), qua Quad9 | địa chỉ IP, cả địa chỉ của trang | nhà mạng nào vận hành |
| [DroneBL](https://dronebl.org) và [Tor Project](https://www.torproject.org), qua Quad9 | địa chỉ IP | nguồn tấn công, proxy mở, cổng ra của mạng Tor |
| Chính trang đó, chỉ khi bạn bấm **Kiểm tra trang** | trang chủ được mở một lần; trang thấy địa chỉ IP của bạn | tiêu đề, còn chạy không, chứng chỉ |

Địa chỉ trong mạng riêng, tên nội bộ và nội dung có bí mật thì không bao giờ được hỏi. Thẻ không bao giờ nói một trang là an toàn: chỉ nói dấu hiệu xấu, hoặc chưa thấy dấu hiệu xấu, và phần nào chưa hỏi được. Danh sách 100.000 website nổi tiếng nhất nằm sẵn trong app, lấy từ [Majestic Million](https://majestic.com/reports/majestic-million) của Majestic ([CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)), rút gọn còn tên miền chính.

## Cấu trúc repo

| Thư mục | Là gì |
|---|---|
| [`devtools/`](devtools/) | App Dev Buddy: `index.html` (trang công cụ) và `macos/` (mã Swift, `build.sh`) |
| [`now/`](now/README.vi.md) | NOW: server Node cục bộ cho tab NOW và plugin Claude Code `/now` |
| `design-review/` | Bản thử thiết kế và ảnh chụp màn hình |
