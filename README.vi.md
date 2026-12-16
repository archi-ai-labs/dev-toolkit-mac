# Dev Tools

*🇬🇧 [English](README.md) · 🇻🇳 Tiếng Việt*

**Dev Tools** là một app thanh menu macOS gom các việc vặt hằng ngày của dân lập trình:

- **Icon thanh menu:** xem nhanh CPU, RAM và hạn mức Claude; chuột phải để mở bảng điều khiển.
- **Trang công cụ** (⌃⌥T): JSON, timestamp, mã hoá/giải mã (Base64, URL, JWT), sinh dữ liệu, cổng đang mở, thông tin máy, bảng lệnh ⌘K và két cục bộ.
- **Kho bộ nhớ tạm** (⌘⇧V): giữ ⌘⇧ rồi bấm V để lùi về những gì đã chép, thả tay để dán.
- **Bảng vùng chọn** (⌃⇧T T): bôi đen chữ ở bất kỳ đâu rồi dịch (Apple Translation chạy offline, hoặc Claude Haiku) hay giải mã.
- **Tab NOW:** các bảng NOW, phiên Claude đang mở, hạn mức Claude, Cursor và Antigravity, lấy từ server NOW chạy trên máy trong [`now/`](now/README.vi.md).
- **Widget màn hình nền** hiện CPU và RAM.

## Cài đặt

```bash
curl -fsSL https://raw.githubusercontent.com/archi-ai-labs/dev-toolkit-mac/main/get.sh | zsh
```

Cần máy Mac Apple Silicon và macOS 26 trở lên. Không cần Xcode, không hỏi mật khẩu.

[`get.sh`](get.sh) tải bản phát hành mới nhất, kiểm checksum và chữ ký bằng chứng chỉ của dự án, đặt **Dev Tools** vào `~/Applications` rồi mở lên. App chưa được Apple notarize, nên hãy dùng lệnh này thay vì tải file zip bằng trình duyệt: macOS sẽ chặn bản tải bằng trình duyệt tới khi bạn cho phép ở Cài đặt hệ thống › Quyền riêng tư & Bảo mật.

Server NOW đi kèm app và đang tắt. Nó chạy tab AI, cổng AI, MCP và phần dịch bằng Claude Haiku, OpenRouter. Muốn bật ở Cài đặt › Chung thì máy cần [Node.js](https://nodejs.org) 18.10 trở lên.

## Dev Tools đặt gì lên máy bạn

Cài đặt › Giới thiệu liệt kê đúng những gì đang có trên máy, kèm nút gỡ.

| Thành phần | Tên bạn có thể thấy | Khi nào có |
|---|---|---|
| App và widget | Dev Tools trong `~/Applications`; DevTools trong Activity Monitor | Lúc cài |
| Server NOW | Dev Tools NOW Server trong Mục đăng nhập; `node` trong Activity Monitor; LaunchAgent `io.github.archi-ai-labs.now-dash` | Khi bạn bật |
| Đo sức khoẻ máy | Dev Tools Mac Health trong Mục đăng nhập; LaunchAgent `local.devtools.mac-health`, lệnh `mac-health` trong `~/.local/bin`, log trong `~/Library/Logs` | Khi bạn bật đo tự động |
| Dữ liệu | `~/Library/Application Support/Dev Tools`, `~/.now-dashboard` | Trong lúc dùng |
| Khoá API và mục Két bí mật | Mục Keychain có tên bắt đầu bằng “Dev Tools” | Khi bạn lưu |

macOS báo “can run in the background” một lần cho mỗi dịch vụ, lúc bạn bật nó.

Mỗi ngày một lần, bản tải về hỏi GitHub danh sách bản phát hành để báo có bản mới. Không gửi gì về máy bạn.

## Lần chạy đầu

Bảng tự mở. Lần đầu, nó mở ở **Cài đặt › Chung**, nơi bạn cấp quyền và bật được "Mở cùng macOS".

- **Trợ năng:** tự dán và đọc chữ đang bôi đen.
- **Ghi màn hình:** chỉ khi bạn bật giao việc cho [nhân vật nổi](#nhân-vật-nổi-thử-nghiệm). Không phần nào khác dùng quyền này.
- **Thông báo:** phiên Claude đang chờ bạn, hoặc cảnh báo sức khoẻ máy. Mỗi loại có công tắc riêng.

Khi còn thiếu quyền, nút Cài đặt hiện số quyền chưa cấp.

- **Dịch bằng Claude Haiku** cần API key Anthropic của bạn. Nhập ở Dev Tools › Kho › Cài đặt; key được cất trong Keychain của macOS, không bao giờ nằm trong file. Chỉ đoạn chữ bạn bôi đen được gửi lên Anthropic. Bộ dịch Apple Translation chạy offline, không cần key.
- **Ngôn ngữ:** mặc định tiếng Anh; đổi sang tiếng Việt ở Settings › Language.

## Mở, thoát, tắt hẳn

| Muốn | Làm |
|---|---|
| Mở lại sau khi thoát | ⌘Space, gõ Dev Tools, bấm Return |
| Hiện bảng khi app đang chạy | ⌃⌥T, hoặc bấm icon trên thanh menu |
| Thoát | Cài đặt › Chung › Thoát Dev Tools, hoặc chuột phải icon. Server NOW và phần đo sức khoẻ máy vẫn chạy. |
| Gỡ khỏi máy | Cài đặt › Giới thiệu › Gỡ Dev Tools…. App vào Thùng rác, các dịch vụ bị gỡ; dữ liệu và khoá được giữ lại. |
| Tắt hẳn mọi thứ | Cài đặt › Chung › Tắt hẳn…. NOW và phần đo sức khoẻ cũng dừng, khởi động lại máy cũng không tự chạy, cho tới khi bạn mở lại Dev Tools. |

## Phím tắt

| Phím | Tác dụng |
|---|---|
| ⌃⌥T | Mở Dev Tools |
| ⌘K | Bảng lệnh (trong Dev Tools) |
| ⌘⇧V | Kho bộ nhớ tạm: giữ ⌘⇧, bấm V để lùi, thả tay để dán |
| ⌃⇧T T | Dịch hoặc giải mã đoạn chữ đang bôi đen |

## Cập nhật

Khi có bản mới, Dev Tools gửi một thông báo với hai nút **Cập nhật** và **Để sau**. Bản mới cũng hiện trong menu chuột phải và ở Cài đặt › Giới thiệu. Chỉ khi bạn bấm Cập nhật thì Dev Tools mới tải về, kiểm file, rồi tự đóng và mở lại.

Chạy lại lệnh cài cũng được. Các bản trước 1.4.0 cập nhật qua Terminal.

## Build từ mã nguồn

| | |
|---|---|
| Xcode | Xcode đầy đủ, không chỉ Command Line Tools: bản build gọi `xcodebuild` và `appintentsmetadataprocessor`. Mở Xcode một lần để đồng ý giấy phép. |
| Node.js | 18.10 trở lên, cho server NOW. Cài bằng nvm hay Homebrew đều được. |
| Python 3 | Bản đi kèm Xcode là đủ. |

```bash
git clone https://github.com/archi-ai-labs/dev-toolkit-mac.git ~/Projects/dev-toolkit-mac && ~/Projects/dev-toolkit-mac/install.sh
```

`install.sh` liệt kê thứ còn thiếu, rồi build app, cài vào `~/Applications` và mở lên. Cập nhật: `git pull && ./install.sh`.

- Để nguyên thư mục này tại chỗ. Server NOW chạy từ đó, nên dời đi thì chạy lại `install.sh`.
- Trình cài thêm một chứng chỉ tự ký, “Dev Tools local signing”, vào keychain đăng nhập. Nó chỉ nằm trên máy bạn, giúp macOS nhớ quyền Trợ năng sau mỗi lần build.
- Muốn cổng khác: `NOW_PORT=4500 ./install.sh`.
- Chuyển qua lại giữa bản build và bản tải về thì chữ ký đổi: cấp lại quyền Trợ năng một lần.

Muốn tạo bản tải về thì chạy [`devtools/macos/package.sh`](devtools/macos/package.sh). Nó ghi file zip và checksum vào `build/`, rồi in lệnh phát hành.

Chạy lại `build.sh` sau mỗi lần sửa mã Swift, `devtools/index.html` hay `now/public/styles.css`. Server NOW đọc file của nó trực tiếp; chỉ cần khởi động lại khi sửa `now/src`:

```bash
launchctl kickstart -k gui/$(id -u)/io.github.archi-ai-labs.now-dash
```

## Cổng AI

NOW cũng trả một API chat kiểu OpenAI trên cùng cổng (`127.0.0.1:4400`). App khác đặt base URL thành `http://127.0.0.1:4400/v1`.

Mỗi nguồn thuộc một trong hai kiểu:

- **key** — OpenRouter (`OPENROUTER_API_KEY`, model `openrouter/free`), Groq (`GROQ_API_KEY`, model `openai/gpt-oss-120b`, `openai/gpt-oss-20b`, `qwen/qwen3.8-27b`) và Claude (`ANTHROPIC_API_KEY`, model `claude-haiku-5-5`). Khi dịch từ Dev Tools, app còn đưa khóa trong Keychain vào bộ nhớ của cổng. Khóa không ghi ra file. Groq là một cổng trên cửa này; bản dịch của Clip vẫn là Apple, Haiku và OpenRouter.
- **local** — không khóa. Trên popover node này tên là **Ollama local**, nói với `http://127.0.0.1:11434/v1`. Gọi model dạng `local/<tên>` (tên model Ollama đã có).

`GET /v1/models` liệt kê model kèm năng lực gắn trước: `language`, `image`, hoặc `video`. Lọc bằng `?capability=image`. Chưa gắn model ảnh hay video nào cho tới khi bạn khai id upstream.

Trên popover, mục Cổng AI có hai cột: node bên trái, cổng bên phải. Kéo node vào cổng, hoặc bấm Cắm vào cổng. Node thiếu khóa có nút Nhập khóa…. Nút Thêm node… tạo một cổng mới. File `~/.now-dashboard/ai.json` vẫn dùng được; dạng nằm ở [`now/ai.example.json`](now/ai.example.json): `mode` là `key` hoặc `local`, `adapter` là `openai` (mọi cổng hiểu chat OpenAI) hoặc `anthropic`. Bản dịch Haiku và OpenRouter của Clip đi qua cổng này. Apple Translation vẫn chạy trên máy.

## Nhân vật nổi (thử nghiệm)

Một nhân vật nhỏ nổi trên các cửa sổ. Chọn một trong chín nhân vật, màu và model trả lời (Claude Opus, Sonnet, Haiku, Fable, model miễn phí của OpenRouter, hoặc model chạy trên máy này qua Ollama) ở **Cài đặt › Thử nghiệm**, hoặc ngay trong khung chat: bấm vào hình nhân vật để đổi, bấm vào tên model dưới tiêu đề để đổi model. Lúc nghĩ, nó mở sách tra cứu hoặc gãi đầu. Mắt nó nhìn theo chuột, và bạn trò chuyện được với nó. Nhấc lên kéo đi thì nó đong đưa, vung tay đạp chân. Đây là ý tưởng đang thử: **mặc định tắt**, bạn bật tắt ở **Cài đặt › Thử nghiệm** hoặc trong menu chuột phải. Tắt rồi thì không còn gì chạy.

| Phần | Cần gì | Gửi gì ra ngoài |
|---|---|---|
| Nhân vật | không cần gì | không gửi gì |
| Dải thông tin và lời nhắc | không cần gì | không gửi gì |
| Trò chuyện | một khoá API bạn chọn trong Két | chữ bạn gõ, tới Anthropic hoặc OpenRouter |
| Trò chuyện bằng AI trên máy | [Ollama](https://ollama.com/download) và một model, không cần khoá | không gửi gì |
| Giao việc (công tắc riêng, cũng mặc định tắt) | quyền Ghi màn hình và Trợ năng | việc bạn giao và ảnh màn hình lúc làm, tới Anthropic |

Hai phần thêm có công tắc riêng, ở **Cài đặt › Thử nghiệm** và trong menu chuột phải:

- **Dải thông tin** cạnh nhân vật: chọn tối đa 4 mục trong giờ, CPU, RAM, pin, mạng, ổ đĩa trống, hạn mức Claude, phiên Claude chờ bạn; hiện dạng một dòng, bảng nhỏ hoặc số to. Bấm vào số để mở trang của nó.
- **Lời nhắc** bằng bong bóng thoại, không phát tiếng: phiên Claude chờ bạn, hạn mức Claude sắp cạn sớm, cảnh báo Sức khoẻ máy hoặc máy sắp hết bộ nhớ, tới lúc nghỉ giải lao. Không muốn loại nào thì tắt loại đó. Nó đợi khi bạn rời máy hoặc khi đang trả lời, và cách nhau ít nhất 10 phút, trừ phiên Claude.

Muốn trò chuyện bằng AI trên máy thì mở Ollama, tải một model (ví dụ `ollama pull gemma3:4b`, khoảng 3 GB), rồi chọn nó trong danh sách model. Nhân vật tự tìm thấy ở `127.0.0.1:11434`. Model cloud của Ollama không hiện trong danh sách, vì chúng gửi chữ bạn gõ tới máy chủ của họ. Khi đổi từ AI trên máy sang Claude hay OpenRouter, đoạn trò chuyện trước đó không bị gửi theo. AI trên máy chỉ trò chuyện được; giao việc cần Claude.

Giao việc có màn riêng: bấm chuột phải vào nhân vật, chọn **Giao việc…**. Việc này dùng khoá Anthropic của bạn và tính tiền vào đó. Luật nằm trong code, không chỉ trong lời dặn AI (`devtools/macos/Buddy/BuddyGuard.swift` và `BuddyAgent.swift`):

- Nó đưa kế hoạch đánh số kèm các app cần dùng, bạn duyệt rồi mới làm. Trước khi duyệt, và trong lúc chờ bạn trả lời, nó không chụp được màn hình.
- Nó hỏi lại khi một bước hỏng hai lần hoặc cần app ngoài kế hoạch; hai điều này do code chặn. Nó cũng được dặn phải hỏi khi cần đổi các bước, nhưng chỗ này chỉ AI tự nhận ra được.
- Nó không bao giờ đụng vào trình quản lý mật khẩu, Keychain Access, terminal, trình soạn script, hộp hỏi mật khẩu của macOS, ô mật khẩu và chính Dev Tools. Các app đó cũng không có trong ảnh chụp.
- Nó hỏi trước những nút gửi, mua, xoá, cho phép, và những nút nó không đọc được tên. Nó xét theo tên nút, nên nút đặt tên gây hiểu nhầm vẫn có thể lọt: hãy để mắt khi nó làm.
- Nó dừng sau 30 thao tác hoặc 5 phút làm việc; nhìn màn hình không tính là thao tác, và đồng hồ dừng lại trong lúc nó chờ bạn. Bấm Esc là dừng ngay.
- Bạn luôn được ưu tiên: nhích chuột thì nó đợi; bấm, gõ hay cuộn thì nó dừng tay và hỏi rồi mới làm tiếp.

## Gỡ cài đặt

```bash
pkill -x DevTools; rm -rf ~/Applications/"Dev Tools.app"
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

## Cấu trúc repo

| Thư mục | Là gì |
|---|---|
| [`devtools/`](devtools/) | App Dev Tools: `index.html` (trang công cụ) và `macos/` (mã Swift, `build.sh`) |
| [`now/`](now/README.vi.md) | NOW: server Node cục bộ cho tab NOW và plugin Claude Code `/now` |
| [`ministats/`](ministats/README.md) | App CPU/RAM chạy riêng, nay đã gộp vào Dev Tools |
| `design-review/` | Bản thử thiết kế và ảnh chụp màn hình |
