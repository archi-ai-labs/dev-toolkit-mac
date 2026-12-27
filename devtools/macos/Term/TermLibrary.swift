import Foundation

// Commands that come with the terminal, to click instead of remember. A click only types one: the person reads it and presses Return.
// What still has to be named (a container, a file) is always the last word, so it can be typed right after.

/// The pages of the Station, where the servers, keys and commands are kept.
enum TermShelf: CaseIterable {
    case servers, keys, commands, library
    var name: String {
        switch self {
        case .servers: L("Servers", "Server")
        case .keys: L("SSH keys", "Key SSH")
        case .commands: L("My commands", "Lệnh của tôi")
        case .library: L("Library", "Thư viện lệnh")
        }
    }
    var icon: String {
        switch self {
        case .servers: "server.rack"
        case .keys: "key"
        case .commands: "star"
        case .library: "books.vertical"
        }
    }
}

struct TermRecipe: Equatable {
    let group: String, name: String, text: String
    /// It changes something on the machine it is typed on; the others only look.
    let changes: Bool
    /// What is still to be typed after it, in a word; empty when nothing is.
    let asks: String
    var command: TermCommand { TermCommand(name: name, text: text, group: group) }
    func fits(_ words: String) -> Bool {
        [name, text, group].contains { Self.found(words, in: $0) }
    }

    /// Letters without their marks find it too: "o dia" is "Ổ đĩa".
    static func found(_ words: String, in s: String) -> Bool {
        func bare(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d") }
        return words.isEmpty || bare(s).contains(bare(words))
    }

    /// In the language of the moment.
    static var all: [TermRecipe] {
        func set(_ group: String, _ list: [(String, String)], changes: [(String, String)] = []) -> [TermRecipe] {
            func one(_ r: (String, String), _ changes: Bool) -> TermRecipe {   // "docker restart {container}"
                let cut = r.1.hasSuffix("}") ? r.1.lastIndex(of: "{") : nil
                return TermRecipe(group: group, name: r.0, text: cut.map { String(r.1[..<$0]) } ?? r.1, changes: changes, asks: cut.map { String(r.1[r.1.index(after: $0)...].dropLast()) } ?? "")
            }
            return list.map { one($0, false) } + changes.map { one($0, true) }
        }
        return set(L("Machine", "Máy"), [
            (L("Disk space", "Ổ đĩa còn trống"), "df -h"),
            (L("Memory", "Bộ nhớ"), "free -h"),
            (L("Up since, and load", "Chạy bao lâu, tải bao nhiêu"), "uptime"),
            (L("Uses most CPU", "Tốn CPU nhất"), "ps aux --sort=-%cpu | head -15"),
            (L("Uses most memory", "Tốn RAM nhất"), "ps aux --sort=-%mem | head -15"),
            (L("Biggest folders here", "Thư mục nặng nhất ở đây"), "du -xh --max-depth=1 . 2>/dev/null | sort -rh | head -20"),
            (L("Which system", "Hệ điều hành gì"), "cat /etc/os-release"),
            (L("Who is signed in", "Ai đang đăng nhập"), "who"),
            (L("Scheduled jobs", "Việc chạy theo giờ"), "crontab -l"),
        ]) + set(L("Logs", "Log"), [
            (L("Follow a file", "Xem file chạy liên tục"), "tail -n 200 -F {file}"),
            (L("Errors of the last hour", "Lỗi trong một giờ qua"), "journalctl -p err --since '1 hour ago' --no-pager"),
            (L("Follow a service", "Xem log một dịch vụ"), "journalctl -n 200 -f -u {\(L("service", "dịch vụ"))}"),
            (L("Kernel messages", "Log của nhân hệ thống"), "dmesg -T | tail -50"),
            (L("Killed for lack of memory", "Bị dừng vì hết RAM"), "dmesg -T | grep -iE 'out of memory|oom'"),
            (L("Space the journal takes", "Log hệ thống nặng bao nhiêu"), "journalctl --disk-usage"),
        ]) + set("Docker", [
            (L("Running containers", "Container đang chạy"), "docker ps"),
            (L("All containers", "Mọi container"), "docker ps -a"),
            (L("CPU and memory of each", "CPU và RAM từng container"), "docker stats --no-stream"),
            (L("Follow a container's log", "Xem log container"), "docker logs --tail 200 -f {container}"),
            (L("Images", "Các image"), "docker images"),
            (L("Space Docker takes", "Docker chiếm bao nhiêu ổ"), "docker system df"),
            (L("Compose: state", "Compose: trạng thái"), "docker compose ps"),
            (L("Compose: follow logs", "Compose: xem log"), "docker compose logs --tail 200 -f"),
        ], changes: [
            (L("Restart a container", "Khởi động lại container"), "docker restart {container}"),
            (L("Compose: start", "Compose: chạy lên"), "docker compose up -d"),
            (L("Compose: newer images", "Compose: tải image mới"), "docker compose pull"),
        ]) + set(L("Services", "Dịch vụ"), [
            (L("Failed services", "Dịch vụ bị lỗi"), "systemctl --failed"),
            (L("Running services", "Dịch vụ đang chạy"), "systemctl list-units --type=service --state=running --no-pager"),
            (L("State of a service", "Trạng thái một dịch vụ"), "systemctl status --no-pager {\(L("service", "dịch vụ"))}"),
            (L("Timers", "Lịch chạy tự động"), "systemctl list-timers --no-pager"),
        ], changes: [
            (L("Restart a service", "Khởi động lại dịch vụ"), "sudo systemctl restart {\(L("service", "dịch vụ"))}"),
        ]) + set(L("Network", "Mạng"), [
            (L("Open ports", "Cổng đang mở"), "ss -tulpn"),
            (L("Open ports (Mac)", "Cổng đang mở (Mac)"), "lsof -nP -iTCP -sTCP:LISTEN"),
            (L("Addresses of this machine", "Địa chỉ IP của máy"), "ip -brief address"),
            (L("Answer of a page", "Trang web trả lời gì"), "curl -sSI {\(L("address", "địa chỉ web"))}"),
            (L("Address of a domain", "Tên miền trỏ về đâu"), "dig +short {\(L("domain", "tên miền"))}"),
            (L("Reach a machine", "Có thông tới máy khác không"), "ping -c 5 {\(L("machine", "tên máy"))}"),
            (L("Connections by state", "Số kết nối đang có"), "ss -s"),
        ]) + set("Nginx", [
            (L("Check the settings", "Kiểm tra cấu hình"), "sudo nginx -t"),
            (L("Follow visits", "Xem lượt truy cập"), "sudo tail -n 200 -F /var/log/nginx/access.log"),
            (L("Follow errors", "Xem lỗi"), "sudo tail -n 200 -F /var/log/nginx/error.log"),
        ], changes: [
            (L("Check, then reload", "Kiểm tra rồi nạp lại"), "sudo nginx -t && sudo systemctl reload nginx"),
        ]) + set("PM2", [
            (L("All apps", "Mọi app"), "pm2 list"),
            (L("Follow an app's log", "Xem log một app"), "pm2 logs --lines 200 {app}"),
            (L("More about an app", "Chi tiết một app"), "pm2 describe {app}"),
        ], changes: [
            (L("Restart an app", "Khởi động lại app"), "pm2 restart {app}"),
        ]) + set("Git", [
            (L("What changed", "Có gì thay đổi"), "git status -sb"),
            (L("Last commits", "Commit gần đây"), "git log --oneline --graph -20"),
            (L("Branches, latest first", "Nhánh, mới nhất trước"), "git branch --sort=-committerdate"),
        ], changes: [
            (L("Take what is new", "Lấy code mới"), "git pull --ff-only"),
        ]) + set("File", [
            (L("Files, latest first", "File mới sửa trước"), "ls -lhat | head -30"),
            (L("Find by name", "Tìm theo tên"), "find . -iname {\(L("name", "tên file"))}"),
            (L("Find text in files", "Tìm chữ trong file"), "grep -rniI --exclude-dir=node_modules --exclude-dir=.git {\(L("words", "chữ cần tìm"))}"),
            (L("Files over 100 MB", "File trên 100 MB"), "find . -xdev -type f -size +100M 2>/dev/null | head -30"),
            (L("What is in an archive", "Xem trong file nén có gì"), "tar -tzf {\(L("archive", "file nén"))}"),
        ], changes: [
            (L("Unpack an archive", "Giải nén"), "tar -xzf {\(L("archive", "file nén"))}"),
        ]) + set("SSH", [
            (L("Keys the agent holds", "Key đang nạp sẵn"), "ssh-add -l"),
            (L("Test a connection", "Thử kết nối"), "ssh -o ConnectTimeout=5 -v {server}"),
        ], changes: [
            (L("Make a new key", "Tạo key mới"), "ssh-keygen -t ed25519"),
            (L("Let your key in on a server", "Cho key của bạn vào server"), "ssh-copy-id {server}"),
        ])
    }
    static func icon(_ group: String) -> String {
        switch group {
        case L("Machine", "Máy"): "cpu"
        case L("Logs", "Log"): "text.alignleft"
        case "Docker": "shippingbox"
        case L("Services", "Dịch vụ"): "gearshape.2"
        case L("Network", "Mạng"): "network"
        case "Nginx": "globe"
        case "PM2": "square.stack.3d.up"
        case "Git": "arrow.triangle.branch"
        case "SSH": "key"
        default: "folder"
        }
    }
    /// The groups in their order, each with what fits.
    static func groups(_ words: String = "") -> [(name: String, list: [TermRecipe])] {
        var out: [(name: String, list: [TermRecipe])] = []
        for r in all where r.fits(words) {
            if out.last?.name == r.group { out[out.count - 1].list.append(r) } else { out.append((r.group, [r])) }
        }
        return out
    }
}
