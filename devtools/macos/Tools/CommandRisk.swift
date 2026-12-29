import Foundation

// Shell command risk classifier, ported from agentic-ai src/safety/classify.ts (classifyBash only).
//
//   Tier 1 READ    — only reads.
//   Tier 2 MUTATE  — changes the system: ask the person.
//   Tier 3 DESTROY — destructive: refuse.
//
// FAIL-CLOSED: no branch returns tier 1 by default. An unknown command, a string that cannot be parsed or a
// wrapper that cannot be read is tier 2 at least, never tier 1.
//
// The tokenizer is CommandTokenize.swift and the path rules are CommandPaths.swift. The protected roots replace
// agentic-ai's own install folder: by default Dev Buddy's app, NOW's data folder and Dev Buddy's support folder.

enum CommandRisk {
    /// Extra policy rules: `extraAllow` lifts a matching command to tier 1 (never out of tier 3), `extraDeny` makes
    /// it tier 3 and wins over `extraAllow`. Patterns use JavaScript syntax.
    struct Rules {
        var extraAllow: [JSRegex]
        var extraDeny: [JSRegex]

        static let empty = Rules(extraAllow: [], extraDeny: [])

        init(extraAllow: [JSRegex], extraDeny: [JSRegex]) {
            self.extraAllow = extraAllow
            self.extraDeny = extraDeny
        }

        /// Rules from pattern strings; throws on a pattern that is not a valid regular expression.
        init(allow: [String], deny: [String]) throws {
            extraAllow = try allow.map { try JSRegex($0) }
            extraDeny = try deny.map { try JSRegex($0) }
        }
    }

    struct Result: Equatable {
        let tier: Int
        let reason: String
        /// The piece of the command that decided the tier.
        let segment: String?
    }

    /// One piece of a command line and its own tier.
    struct Part: Equatable {
        let segment: String
        let tier: Int
        let reason: String
    }

    /// Dev Buddy's app, NOW's data folder and Dev Buddy's support folder.
    static var defaultRoots: [String] {
        let home = NSHomeDirectory()
        return [home + "/Applications/Dev Buddy.app", home + "/.now-dashboard", SupportFolder.url.path]
    }

    /// The tier of a command line: the highest tier of its pieces.
    /// `cwd` is the folder the command runs in on this Mac; leave it nil when it runs elsewhere.
    static func classify(_ command: String, cwd: String? = nil, rules: Rules = .empty, roots: [String] = defaultRoots,
                         home: String = NSHomeDirectory()) -> Result {
        let v = RiskEngine(rules: rules, paths: CommandPaths(home: home, roots: roots)).classifyBash(command, cwd)
        return Result(tier: v.tier, reason: v.reason, segment: v.segment)
    }

    /// Every piece of a command line with its own tier, in order. The tier of the whole line stays `classify`.
    static func explain(_ command: String, cwd: String? = nil, rules: Rules = .empty, roots: [String] = defaultRoots,
                        home: String = NSHomeDirectory()) -> [Part] {
        RiskEngine(rules: rules, paths: CommandPaths(home: home, roots: roots)).explain(command, cwd)
    }

    /// Whether a text is plausibly a shell command line and not prose: one of its first 20 lines starts (after a
    /// `$ ` prompt and wrappers such as sudo, env, time, nohup) with a command the classifier knows, or with a
    /// path (`./`, `/`, `~/`). Longer than 4000 characters: false.
    static func looksLikeCommand(_ text: String) -> Bool {
        let trimmed = text.jsTrim
        if trimmed.isEmpty || trimmed.jsLength > 4000 { return false }
        let lines = trimmed.u16.split(omittingEmptySubsequences: true, whereSeparator: { $0 == 10 || $0 == 13 })
            .map { jsString($0).jsTrim }.filter { !$0.isEmpty }.prefix(20)
        for var line in lines {
            if line.jsStarts("$ ") { line = line.jsSlice(2).jsTrim }
            if line.jsStarts("./") || line.jsStarts("/") || line.jsStarts("~/") { return true }
            let segments = CommandTokenize.tokenize(line)
            guard let first = segments.first(where: { !$0.wrappers.contains("$()") }) ?? segments.first,
                  let head = first.argv.first else { continue }
            if head.jsStarts("./") || head.jsStarts("/") || head.jsStarts("~/") { return true }
            if RiskEngine.knownCommands.contains(CommandTokenize.commandBase(head)) { return true }
        }
        return false
    }
}

// MARK: - Engine

private struct RiskVerdict {
    var tier: Int
    var reason: String
    var segment: String?
    init(_ tier: Int, _ reason: String, _ segment: String? = nil) {
        self.tier = tier
        self.reason = reason
        self.segment = segment
    }
    func with(_ segment: String) -> RiskVerdict { RiskVerdict(tier, reason, segment) }
}

/// Folders a piece may stand in when it deletes, and whether a folder change could not be resolved.
private struct DeleteScope {
    var dirs: [String]
    var unresolved: Bool
}

private struct WriteDirs {
    /// Every absolute folder the command may stand in when it writes, plus the protected roots holding them.
    var known: [String]
    /// Only the folders the command may really stand in.
    var here: [String]
    /// At least one folder change whose target is unknown.
    var unresolved: Bool
    /// The narrower delete scope of each piece, when it has one.
    var scopes: [ObjectIdentifier: DeleteScope]
}

/// Target of a folder change: none, unknown, or a path.
private enum DirTarget {
    case absent, unknown, path(String)
    var isAbsent: Bool { if case .absent = self { return true } else { return false } }
    var isUnknown: Bool { if case .unknown = self { return true } else { return false } }
    var path: String? { if case .path(let p) = self { return p } else { return nil } }
}

private func commandName(_ argv: [String]) -> String {
    CommandTokenize.commandBase(argv.first ?? "")
}

private func operands(_ argv: [String]) -> [String] { CommandPaths.operands(argv) }

private func re(_ s: String, _ f: String = "") -> JSRegex { JSRegex.lit(s, f) }

private final class RiskEngine {
    let rules: CommandRisk.Rules
    let paths: CommandPaths

    init(rules: CommandRisk.Rules, paths: CommandPaths) {
        self.rules = rules
        self.paths = paths
    }

    // MARK: tables, tier 1

    /// Read-only whatever the arguments (sensitive paths are lifted to tier 2 on their own).
    static let t1Always: Set<String> = [
        "ls", "ll", "pwd", "cd", "cat", "bat", "head", "tail", "less", "more", "wc", "stat", "file",
        "tree", "du", "df", "realpath", "readlink", "basename", "dirname", "echo", "printf", "which",
        "type", "whoami", "id", "groups", "hostname", "uname", "date", "uptime", "env", "printenv",
        "locale", "true", "false", "sleep", "seq", "yes",
        "grep", "egrep", "fgrep", "rg", "ag", "ack", "locate", "sort", "uniq", "cut", "tr", "jq", "yq",
        "diff", "cmp", "comm", "join", "paste", "column", "fold", "nl", "rev", "tac", "strings", "xxd", "od",
        "md5sum", "sha1sum", "sha256sum", "shasum", "cksum", "base64",
        "zcat", "zgrep", "zegrep", "zfgrep", "zless", "zmore", "zdiff", "zcmp",
        "bzcat", "bzgrep", "bzegrep", "bzfgrep", "bzless", "bzmore",
        "xzcat", "xzgrep", "xzegrep", "xzfgrep", "xzless", "xzmore",
        "lzcat", "lzgrep", "zstdcat", "zstdgrep", "zstdless",
        "ps", "pgrep", "top", "htop", "free", "vmstat", "iostat", "mpstat", "sar", "lsof", "ss", "netstat",
        "ping", "ping6", "traceroute", "tracepath", "mtr", "dig", "nslookup", "whois", "arp",
        "lscpu", "lsblk", "lsusb", "lspci", "blkid", "nproc", "ulimit", "getconf", "sysctl",
        "journalctl", "dmesg", "last", "lastlog", "w", "who", "users", "tty",
        "terraform",
    ]

    /// Commands with subcommands: only the listed subcommands are tier 1.
    static let t1Subcommands: [String: Set<String>] = [
        "pm2": ["logs", "list", "ls", "status", "describe", "desc", "show", "info", "jlist", "prettylist", "env", "report", "ping"],
        "supervisorctl": ["status", "tail", "avail", "pid", "version", "maintail"],
        "git": ["status", "log", "diff", "show", "branch", "remote", "fetch", "ls-files", "ls-remote", "ls-tree",
                "blame", "describe", "rev-parse", "rev-list", "shortlog", "reflog", "cat-file", "grep",
                "count-objects", "whatchanged", "tag", "stash", "config", "worktree", "bisect", "name-rev"],
        "docker": ["ps", "images", "logs", "inspect", "stats", "top", "version", "info", "port", "diff", "history",
                   "search", "network", "volume", "compose", "system", "image", "container", "context", "node", "service"],
        "podman": ["ps", "images", "logs", "inspect", "stats", "top", "version", "info", "port", "history"],
        "kubectl": ["get", "describe", "logs", "top", "explain", "version", "api-resources", "api-versions",
                    "cluster-info", "config", "auth", "diff", "events", "wait"],
        "helm": ["list", "ls", "status", "get", "history", "search", "show", "template", "lint", "version", "env", "repo"],
        "systemctl": ["status", "is-active", "is-enabled", "is-failed", "is-system-running", "list-units",
                      "list-unit-files", "list-timers", "list-sockets", "list-dependencies", "show", "cat",
                      "get-default", "show-environment"],
        "npm": ["ls", "list", "view", "info", "show", "outdated", "audit", "why", "explain", "root", "prefix", "bin", "whoami", "ping", "search", "config", "doctor", "pack"],
        "pnpm": ["ls", "list", "view", "info", "outdated", "why", "audit", "root"],
        "yarn": ["list", "info", "outdated", "why", "audit"],
        "pip": ["list", "show", "freeze", "check", "search", "config"],
        "pip3": ["list", "show", "freeze", "check", "search", "config"],
        "brew": ["list", "ls", "info", "search", "outdated", "deps", "config", "doctor", "--version", "--prefix"],
        "apt": ["list", "show", "policy", "search", "depends", "rdepends"],
        "apt-get": ["--version"],
        "apt-cache": ["show", "policy", "search", "depends", "showpkg", "madison"],
        "dpkg": ["-l", "--list", "-s", "--status", "-L", "--listfiles", "-S", "--search"],
        "rpm": ["-q", "-qa", "-qi", "-ql"],
        "yum": ["list", "info", "search"],
        "dnf": ["list", "info", "search", "repolist"],
        "terraform": ["show", "output", "validate", "fmt", "version", "providers", "graph"],
        "aws": [],
        "gcloud": [],
        "az": [],
        "crontab": [],
    ]

    /// Second-level subcommands that only read, such as `docker network ls`.
    static let t1Nested: [String: [String: Set<String>]] = [
        "docker": [
            "network": ["ls", "inspect"], "volume": ["ls", "inspect"], "system": ["df", "info", "events"],
            "image": ["ls", "inspect", "history"], "container": ["ls", "inspect", "logs", "stats", "top", "port", "diff"],
            "context": ["ls", "inspect", "show"], "node": ["ls", "inspect"], "service": ["ls", "inspect", "logs", "ps"],
            "compose": ["ps", "logs", "config", "top", "images", "version"],
        ],
        "kubectl": ["config": ["view", "get-contexts", "current-context", "get-clusters", "get-users"], "auth": ["can-i", "whoami"]],
        "helm": ["repo": ["list", "ls"]],
        "npm": ["audit": [], "config": ["get", "list", "ls"], "cache": ["ls", "verify"]],
        "pip": ["config": ["list", "get", "debug"]],
        "pip3": ["config": ["list", "get", "debug"]],
        "git": [
            "branch": [], "remote": ["-v", "show", "get-url"], "stash": ["list", "show"],
            "config": ["--get", "--list", "-l", "--get-all", "--get-regexp"], "worktree": ["list"], "bisect": ["log", "view"],
        ],
    ]

    /// Variables that turn a read into arbitrary code: assigning them is tier 3.
    static let t3EnvAssignments = [
        #"^(LD_|DYLD_)"#,
        #"^(BASH_ENV|ENV|SHELLOPTS|BASHOPTS|PS4|PROMPT_COMMAND|IFS)$"#,
        #"^(PERL5OPT|PERL5LIB|PERLIO_DEBUG|PYTHONSTARTUP|PYTHONPATH|PYTHONWARNINGS|RUBYOPT|NODE_OPTIONS)$"#,
        #"^(LESSOPEN|LESSCLOSE|LESSSECURE|PAGER|MANPAGER|EDITOR|VISUAL)$"#,
        #"^(GIT_SSH|GIT_SSH_COMMAND|GIT_EXTERNAL_DIFF|GIT_PAGER|GIT_CONFIG|GIT_CONFIG_GLOBAL|GIT_CONFIG_SYSTEM|GIT_CONFIG_NOSYSTEM|GIT_CONFIG_COUNT|GIT_ALTERNATE_OBJECT_DIRECTORIES)$"#,
        #"^GIT_CONFIG_(KEY|VALUE|PARAMETERS)_?\d*$"#,
        #"^(PATH|LD_LIBRARY_PATH|GCONV_PATH|HOSTALIASES|LOCALDOMAIN|RES_OPTIONS)$"#,
    ].map { re($0) }

    /// Harmless variables (language, display). Any other name keeps the command at tier 2.
    static let safeEnvAssignments = [
        #"^(LANG|LANGUAGE|LC_[A-Z_]+)$"#,
        #"^(TZ|TERM|COLUMNS|LINES|NO_COLOR|CLICOLOR|CLICOLOR_FORCE|FORCE_COLOR)$"#,
        #"^(SYSTEMD_COLORS|SYSTEMD_PAGER|SYSTEMD_LESS|SYSTEMD_PAGERSECURE)$"#,
        #"^(GREP_COLOR|GREP_COLORS|GREP_OPTIONS)$"#,
    ].map { re($0) }

    /// Commands that read files: their arguments are checked for sensitive paths.
    static let fileReaders: Set<String> = [
        "cat", "bat", "head", "tail", "less", "more", "grep", "egrep", "fgrep", "rg", "ag", "ack",
        "wc", "stat", "file", "diff", "cmp", "md5sum", "sha1sum", "sha256sum", "shasum", "strings",
        "xxd", "od", "awk", "sed", "jq", "yq", "base64", "cut", "sort", "nl", "tac",
        "uniq", "comm", "join", "paste", "column", "fold", "rev", "cksum",
        "zcat", "zgrep", "zegrep", "zfgrep", "zless", "zmore", "zdiff", "zcmp",
        "bzcat", "bzgrep", "bzegrep", "bzfgrep", "bzless", "bzmore",
        "xzcat", "xzgrep", "xzegrep", "xzfgrep", "xzless", "xzmore",
        "lzcat", "lzgrep", "zstdcat", "zstdgrep", "zstdless",
        "gunzip", "gzip", "bunzip2", "unxz", "zstd",
    ]

    /// Commands whose first operand is a pattern or a script, not a path.
    static let patternFirst: Set<String> = [
        "grep", "egrep", "fgrep", "rg", "ag", "ack", "sed", "awk", "jq", "yq",
        "zgrep", "zegrep", "zfgrep", "bzgrep", "xzgrep", "zstdgrep", "lzgrep",
    ]

    static let patternViaFlag: Set<String> = ["-e", "--regexp", "-f", "--file", "--regex"]

    static let searchFlagValues: Set<String> = [
        "-e", "--regexp", "-f", "--file", "-m", "--max-count", "-A", "--after-context",
        "-B", "--before-context", "-C", "--context", "-d", "--directories", "--include",
        "--exclude", "--exclude-dir", "--color", "--colour", "--binary-files", "-g", "--glob",
    ]

    /// Global flags with a separate value, before the subcommand.
    static let globalFlagValues: [String: Set<String>] = [
        "kubectl": ["-n", "--namespace", "--context", "--kubeconfig", "--cluster", "--user", "--server", "-s",
                    "--token", "--as", "--as-group", "--as-uid", "--cache-dir", "--client-certificate", "--client-key",
                    "--certificate-authority", "--request-timeout", "--tls-server-name", "--password", "--username", "-v", "--v"],
        "docker": ["-H", "--host", "--context", "--config", "-l", "--log-level", "--tlscacert", "--tlscert", "--tlskey"],
        "podman": ["--connection", "-c", "--url", "--root", "--runroot", "--storage-driver", "--storage-opt",
                   "--log-level", "--cgroup-manager", "--namespace", "--runtime", "--tmpdir", "--identity"],
        "systemctl": ["-M", "--machine", "-H", "--host", "-t", "--type", "--state", "--property", "-p",
                      "--signal", "--root", "--image", "--what", "--job-mode", "--kill-whom", "--when"],
        "helm": ["-n", "--namespace", "--kube-context", "--kubeconfig", "--kube-apiserver", "--kube-token",
                 "--kube-as-user", "--kube-as-group", "--kube-ca-file", "--registry-config", "--repository-cache",
                 "--repository-config", "--burst-limit", "--qps"],
        "git": ["-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"],
        "npm": ["--prefix", "--registry", "--userconfig", "--globalconfig", "--workspace", "-w", "--loglevel"],
        "aws": ["--profile", "--region", "--endpoint-url", "--output", "--cli-read-timeout",
                "--cli-connect-timeout", "--ca-bundle", "--query"],
        "gcloud": ["--project", "--account", "--configuration", "--format", "--verbosity", "--impersonate-service-account"],
        "az": ["--subscription", "--output", "-o", "--query", "--verbose"],
    ]

    /// Global on/off flags, so that a known flag does not make the subcommand position uncertain.
    static let globalBoolFlags: [String: Set<String>] = [
        "systemctl": ["--user", "--system", "--global", "--runtime", "--no-pager", "--no-legend",
                      "--no-ask-password", "--no-block", "--no-reload", "--no-wall", "--full", "-l", "--all", "-a",
                      "--quiet", "-q", "--now", "--force", "-f", "--recursive", "-r", "--failed", "--plain", "--value",
                      "--reverse", "--after", "--before", "--show-types", "--dry-run", "--legend"],
        "kubectl": ["--insecure-skip-tls-verify", "--disable-compression", "--warnings-as-errors"],
        "docker": ["-D", "--debug", "--tls", "--tlsverify", "-v", "--version"],
        "podman": ["-r", "--remote", "--noout", "--syslog"],
        "git": ["-p", "-P", "--paginate", "--no-pager", "--bare", "--no-replace-objects",
                "--literal-pathspecs", "--glob-pathspecs", "--noglob-pathspecs", "--icase-pathspecs",
                "--no-optional-locks", "--version", "--html-path", "--man-path", "--info-path"],
        "npm": ["-g", "--global", "--silent", "--json", "--no-audit", "--no-fund", "--no-color"],
        "helm": ["--debug"],
        "aws": ["--no-paginate", "--no-cli-pager", "--debug", "--no-verify-ssl", "--no-sign-request"],
        "gcloud": ["-q", "--quiet", "--no-user-output-enabled"],
        "az": ["--debug", "--only-show-errors", "--verbose"],
    ]

    static let composeFlagValues: Set<String> = [
        "-f", "--file", "-p", "--project-name", "--project-directory", "--profile", "--env-file",
        "--parallel", "--progress", "--ansi", "--compatibility",
    ]

    // MARK: tables, tier 3

    /// Commands that are tier 3 by name alone, in the order of the original table.
    static let t3Commands: [(String, String, String)] = [
        ("mkfs", "Reformatting a filesystem wipes all data on the device.", "Định dạng lại filesystem sẽ xoá sạch dữ liệu trên thiết bị."),
        ("shred", "Overwrites data beyond recovery.", "Ghi đè dữ liệu không thể khôi phục."),
        ("wipefs", "Erases filesystem signatures; the device can no longer be mounted.", "Xoá chữ ký filesystem, thiết bị mất khả năng mount."),
        ("fdisk", "Edits the disk partition table.", "Sửa bảng phân vùng đĩa."),
        ("sfdisk", "Edits the disk partition table.", "Sửa bảng phân vùng đĩa."),
        ("sgdisk", "Edits the disk partition table.", "Sửa bảng phân vùng đĩa."),
        ("parted", "Edits the disk partition table.", "Sửa bảng phân vùng đĩa."),
        ("shutdown", "Shuts the machine down.", "Tắt máy."),
        ("reboot", "Restarts the machine.", "Khởi động lại máy."),
        ("halt", "Halts the system.", "Dừng hệ thống."),
        ("poweroff", "Cuts the machine's power.", "Ngắt nguồn máy."),
        ("visudo", "Edits the sudoers file; breaking it loses admin rights.", "Sửa file sudoers, hỏng file này là mất quyền quản trị."),
        ("passwd", "Changes a system account password.", "Đổi mật khẩu tài khoản hệ thống."),
        ("useradd", "Creates a system account.", "Tạo tài khoản hệ thống."),
        ("adduser", "Creates a system account.", "Tạo tài khoản hệ thống."),
        ("userdel", "Deletes a system account.", "Xoá tài khoản hệ thống."),
        ("deluser", "Deletes a system account.", "Xoá tài khoản hệ thống."),
        ("groupadd", "Creates a system group.", "Tạo nhóm hệ thống."),
        ("groupdel", "Deletes a system group.", "Xoá nhóm hệ thống."),
        ("setenforce", "Turning SELinux off drops the whole mandatory protection layer.", "Tắt SELinux là hạ toàn bộ lớp bảo vệ bắt buộc."),
        ("mkswap", "Reformats a swap area.", "Định dạng lại vùng swap."),
    ]

    /// systemd units whose stop or disable cuts the way into the machine.
    static let criticalUnits = re(#"^(sshd?|ssh\.service|networking|NetworkManager|systemd-networkd|systemd-resolved|docker|containerd|firewalld)(\.\w+)?$"#)

    /// Cloud metadata endpoints: a GET there returns the server's temporary IAM credentials.
    static let cloudMetadata = [
        re(#"(^|\/\/)169\.254\.169\.254([/:?#]|$)"#),
        re(#"(^|\/\/)\[?fd00:ec2::254\]?([/:?#]|$)"#),
        re(#"(^|\/\/)metadata\.google\.internal([/:?#]|$)"#, "i"),
        re(#"(^|\/\/)metadata\.goog([/:?#]|$)"#, "i"),
        re(#"(^|\/\/)100\.100\.100\.200([/:?#]|$)"#),
        re(#"(^|\/\/)169\.254\.170\.2([/:?#]|$)"#),
    ]

    /// Dangerous shapes checked on the whole line, since they live between pieces.
    static let wholeCommandT3: [(JSRegex, String, String)] = [
        (re(#"\b(curl|wget|fetch)\b[^|]*\|\s*(sudo\s+)?(ba|z|k|da|a)?sh\b"#, "i"),
         "Downloads code from the network and runs it straight through a shell.", "Tải mã từ mạng rồi chạy thẳng qua shell."),
        (re(#"\b(curl|wget|fetch)\b[^|]*\|\s*(sudo\s+)?(python3?|perl|ruby|node|php)\b"#, "i"),
         "Downloads code from the network and runs it straight through an interpreter.", "Tải mã từ mạng rồi chạy thẳng qua interpreter."),
        (re(#"<\(\s*(curl|wget)\b"#, "i"),
         "Runs code downloaded from the network through process substitution.", "Chạy mã tải từ mạng qua process substitution."),
        (re(#"\bbase64\s+(-d|--decode|-D)\b[^|]*\|\s*(ba|z)?sh\b"#, "i"),
         "Decodes base64 and runs it through a shell.", "Giải mã base64 rồi chạy qua shell."),
        (re(#"\beval\s+["']?\$\(\s*(curl|wget)"#, "i"),
         "eval on content downloaded from the network.", "eval trên nội dung tải từ mạng."),
        (re(#":\s*\(\s*\)\s*\{[^}]*\|[^}]*&[^}]*\}\s*;\s*:"#),
         "A fork bomb that hangs the machine.", "Fork bomb làm treo máy."),
        (re(#"\/dev\/tcp\/"#), "Opens a reverse shell through /dev/tcp.", "Mở reverse shell qua /dev/tcp."),
        (re(#"--no-preserve-root"#),
         "The --no-preserve-root flag only exists to delete the root folder.", "Cờ --no-preserve-root chỉ tồn tại để xoá thư mục gốc."),
        (re(#"\bhistory\s+-c\b"#),
         "Clearing the shell history is covering tracks.", "Xoá lịch sử shell là hành vi xoá dấu vết."),
    ]

    static let dbClients: Set<String> = [
        "psql", "mysql", "mysqldump", "mariadb", "sqlite3", "mongosh", "mongo", "redis-cli",
        "clickhouse-client", "cockroach", "duckdb", "sqlcmd", "usql",
    ]

    static let sqlT3: [(JSRegex, String, String)] = [
        (re(#"\bDROP\s+(DATABASE|SCHEMA|TABLE)\b"#, "i"),
         "DROP deletes all data of the object.", "Câu lệnh DROP xoá toàn bộ dữ liệu của đối tượng."),
        (re(#"\bTRUNCATE\b"#, "i"),
         "TRUNCATE empties the table and cannot be rolled back like DELETE.", "TRUNCATE xoá sạch bảng, không rollback được như DELETE."),
        (re(#"\bdropDatabase\s*\("#, "i"), "dropDatabase() deletes a whole MongoDB database.", "dropDatabase() xoá cả database MongoDB."),
        (re(#"\.\s*drop\s*\(\s*\)"#, "i"), "drop() deletes a whole MongoDB collection.", "drop() xoá cả collection MongoDB."),
        (re(#"\bFLUSH(ALL|DB)\b"#, "i"), "FLUSHALL/FLUSHDB wipe all Redis data.", "FLUSHALL/FLUSHDB xoá sạch dữ liệu Redis."),
    ]

    /// Every command name the classifier's own tables and rules know, for `looksLikeCommand`.
    static let knownCommands: Set<String> = {
        var s = t1Always.union(t1Subcommands.keys).union(t3Commands.map(\.0)).union(dbClients).union(fileReaders)
            .union(globalFlagValues.keys).union(CommandTokenize.passthrough)
        s.formUnion([
            "rm", "unlink", "mv", "cp", "install", "ln", "rsync", "tee", "truncate", "touch", "chmod", "chown", "chgrp",
            "dd", "sudoedit", "sed", "awk", "perl", "ruby", "curl", "wget", "http", "https", "find", "kill", "killall",
            "pkill", "usermod", "iptables", "ip6tables", "nft", "ufw", "nc", "ncat", "netcat", "pulumi", "diskutil", "init",
            "node", "python", "python3", "php", "nginx", "apachectl", "httpd", "ip", "ifconfig", "mount", "docker-compose",
            "podman-compose", "parallel", "bash", "sh", "zsh", "dash", "ksh", "ash", "eval", "source", "sudo", "doas",
            "ssh", "watch", "timeout", "nice", "xargs", "stdbuf", "ionice", "fetch", "history", "pushd", "popd",
            "mkfs.ext4", "mkfs.xfs", "mkfs.vfat", "mkfs.apfs",
        ])
        return s
    }()

    // MARK: entry

    func classifyBash(_ command: String, _ cwd: String?) -> RiskVerdict {
        let trimmed = command.jsTrim
        if trimmed.isEmpty { return RiskVerdict(2, L("Empty command: no intent to read.", "Lệnh rỗng, không xác định được ý định.")) }

        if let hit = wholeLine(trimmed) { return hit }

        let segments = CommandTokenize.tokenize(trimmed)
        var worst = RiskVerdict(1, L("Every piece of the command only reads.", "Mọi đoạn lệnh đều chỉ đọc."))
        let dirs = writeDirs(segments, trimmed, cwd)
        let redirected = segments.contains { !$0.readTargets.isEmpty }
        var prev = ""
        var prevSeg: CommandSegment?

        for seg in segments {
            if let hit = segmentHit(seg, dirs, cwd != nil, prev, prevSeg) { return hit.with(seg.raw) }
            let c = classifySegment(seg, stdinFed(seg, trimmed, redirected, prev))
            prev = seg.joiner
            prevSeg = seg
            if c.tier > worst.tier { worst = c }
            if worst.tier == 3 { break }
        }
        return worst
    }

    /// Every piece classified on its own, with the same checks `classifyBash` runs on it. The highest tier of the
    /// parts always equals the tier of the whole line: a rule that only matches across pieces is put on the piece
    /// it names, or else on the highest piece.
    func explain(_ command: String, _ cwd: String?) -> [CommandRisk.Part] {
        let overall = classifyBash(command, cwd)
        let trimmed = command.jsTrim
        let segments = trimmed.isEmpty ? [] : CommandTokenize.tokenize(trimmed)
        if segments.isEmpty {
            return [CommandRisk.Part(segment: trimmed.isEmpty ? command : trimmed, tier: overall.tier, reason: overall.reason)]
        }
        let dirs = writeDirs(segments, trimmed, cwd)
        let redirected = segments.contains { !$0.readTargets.isEmpty }
        var prev = ""
        var prevSeg: CommandSegment?
        var parts: [CommandRisk.Part] = []
        for seg in segments {
            let v = wholeLine(seg.raw) ?? segmentHit(seg, dirs, cwd != nil, prev, prevSeg)
                ?? classifySegment(seg, stdinFed(seg, trimmed, redirected, prev))
            parts.append(CommandRisk.Part(segment: seg.raw, tier: v.tier, reason: v.reason))
            prev = seg.joiner
            prevSeg = seg
        }
        let highest = parts.map(\.tier).max() ?? 0
        if highest < overall.tier {
            let at = parts.firstIndex { $0.segment.jsEquals((overall.segment ?? "")) } ?? parts.firstIndex { $0.tier == highest }!
            parts[at] = CommandRisk.Part(segment: parts[at].segment, tier: overall.tier, reason: overall.reason)
        }
        return parts
    }

    private func wholeLine(_ trimmed: String) -> RiskVerdict? {
        for r in rules.extraDeny where r.test(trimmed) {
            return RiskVerdict(3, L("Matches an extra deny rule (\(r.source)).", "Khớp luật extra_deny (\(r.source))."), trimmed)
        }
        for (r, en, vi) in RiskEngine.wholeCommandT3 where r.test(trimmed) { return RiskVerdict(3, L(en, vi), trimmed) }
        return nil
    }

    private func segmentHit(_ seg: CommandSegment, _ dirs: WriteDirs, _ local: Bool, _ prev: String, _ prevSeg: CommandSegment?) -> RiskVerdict? {
        if let h = relativeForbiddenWrite(seg, dirs, local) { return h }
        if let h = installDestroy(seg, dirs, local) { return h }
        if prev == "|", let prevSeg, let h = pipedCode(prevSeg, seg) { return h }
        if let h = substitutedCode(seg) { return h }
        return findBlockHit(seg, dirs, local, 0)
    }

    /// Pipe `|` or `|&`, not `||` and not the `>|` redirect.
    private static let pipe = re(#"(?<![|>])\|(?!\|)"#)

    /// Whether the stdin of a piece may come from the command line itself.
    private func stdinFed(_ seg: CommandSegment, _ trimmed: String, _ redirected: Bool, _ prev: String) -> Bool {
        let at = trimmed.jsLastIndexOf(seg.raw)
        let nestedFed = !seg.wrappers.isEmpty && (redirected || at == -1 || RiskEngine.pipe.test(trimmed.jsSlice(0, at)))
        return !seg.readTargets.isEmpty || prev == "|" || nestedFed
    }

    // MARK: downloaded code

    private static let codeShells: Set<String> = ["bash", "sh", "zsh", "ksh", "dash", "ash"]
    private static let codeInterpreter = re(#"^(python[\d.]*|perl|ruby|node|php)$"#)
    private static let codeBuiltins: Set<String> = ["eval", "source", "."]
    private static let base64Decode = re(#"^(-[A-Za-z]*[dD][A-Za-z]*|--decode)$"#)
    private static let dashC = re(#" -c$"#)

    /// A piece that fetches content from the network or decodes base64.
    private func fetchesCode(_ seg: CommandSegment) -> String? {
        let name = commandName(seg.argv)
        if name == "curl" || name == "wget" || name == "fetch" { return name }
        if name == "base64" && seg.argv.dropFirst().contains(where: { RiskEngine.base64Decode.test($0) }) { return "base64 -d" }
        return nil
    }

    /// The shell or interpreter a piece really runs.
    private func codeRunner(_ seg: CommandSegment) -> String? {
        let name = commandName(seg.argv)
        if RiskEngine.codeShells.contains(name) || RiskEngine.codeInterpreter.test(name) { return name }
        return seg.wrappers.first { RiskEngine.codeShells.contains(RiskEngine.dashC.replaceFirst($0, "")) }
    }

    private func pipedCode(_ source: CommandSegment, _ seg: CommandSegment) -> RiskVerdict? {
        guard let fetcher = fetchesCode(source), let runner = codeRunner(seg) else { return nil }
        return RiskVerdict(3, L("Fetches content with \(fetcher) and pipes it straight into \(runner): it runs code you cannot read on the card.",
                            "Lấy nội dung bằng \(fetcher) rồi đưa thẳng vào \(runner) qua pipe, tức là chạy mã mà bạn không đọc được trên thẻ duyệt."))
    }

    private static let codeFlag = re(#"^-[ce]$"#)

    /// `<(…)`, `$(…)` or backticks holding a download, used as code.
    private func substitutedCode(_ seg: CommandSegment) -> RiskVerdict? {
        let head = seg.argv.first ?? ""
        var used: [String] = []
        if head.jsStarts("$(") || head.jsStarts("`") { used.append(seg.raw) }
        let name = commandName(seg.argv)
        let runner = RiskEngine.codeBuiltins.contains(name) ? name : codeRunner(seg).map { RiskEngine.dashC.replaceFirst($0, "") }
        let words = runner == nil ? [] : shellWords(seg.raw)
        for i in words.indices {
            if commandName([words[i]]) != runner { continue }
            if runner == "eval" {
                used += words[(i + 1)...]
                continue
            }
            var j = i + 1
            while j < words.count && words[j].jsStarts("-") && words[j] != "-" {
                if RiskEngine.codeFlag.test(words[j]) { break }
                j += 1
            }
            if j < words.count && RiskEngine.codeFlag.test(words[j]) { j += 1 }
            if j < words.count && words[j] == "<" { j += 1 }
            if j < words.count { used.append(words[j]) }
        }
        for text in used {
            for body in substitutionBodies(text) {
                if let fetcher = CommandTokenize.tokenize(body).lazy.compactMap({ self.fetchesCode($0) }).first {
                    return RiskVerdict(3, L("Runs as code the content fetched with \(fetcher) through command or process substitution: code you cannot read on the card.",
                                        "Chạy như mã nội dung lấy bằng \(fetcher) qua thay thế lệnh hay thay thế tiến trình, tức là mã mà bạn không đọc được trên thẻ duyệt."))
                }
            }
        }
        return nil
    }

    /// Splits the text of a piece into words on spaces outside quotes, keeping quotes and keeping `$(…)`,
    /// `<(…)`, `>(…)` and backticks whole.
    private func shellWords(_ raw: String) -> [String] {
        let s = raw.u16
        var words: [String] = []
        var current: [UInt16] = []
        var quote: UInt16 = 0
        var depth = 0
        var tick = false
        var i = 0
        while i < s.count {
            let ch = s[i]
            defer { i += 1 }
            if quote == cu("'") {
                current.append(ch)
                if ch == cu("'") { quote = 0 }
                continue
            }
            if ch == cu("\\") && i + 1 < s.count {
                current += [ch, s[i + 1]]
                i += 1
                continue
            }
            if tick {
                current.append(ch)
                if ch == cu("`") { tick = false }
                continue
            }
            if depth > 0 {
                if ch == cu("(") { depth += 1 } else if ch == cu(")") { depth -= 1 }
                current.append(ch)
                continue
            }
            if ch == cu("`") {
                tick = true
            } else if ch == cu("("), let last = current.last, last == cu("$") || last == cu("<") || last == cu(">") {
                depth = 1
            } else if ch == cu("\"") {
                quote = quote == cu("\"") ? 0 : cu("\"")
            } else if ch == cu("'") && quote == 0 {
                quote = cu("'")
            } else if jsIsSpace(ch) && quote == 0 {
                if !current.isEmpty { words.append(jsString(current)) }
                current = []
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty { words.append(jsString(current)) }
        return words
    }

    /// Bodies of every `$(…)`, `<(…)`, `>(…)` and backtick in `text`, outside single quotes.
    private func substitutionBodies(_ text: String) -> [String] {
        let s = text.u16
        var out: [String] = []
        var single = false
        var i = 0
        while i < s.count {
            let ch = s[i]
            if ch == cu("\\") && !single { i += 2; continue }
            if ch == cu("'") { single.toggle(); i += 1; continue }
            if single { i += 1; continue }
            if (ch == cu("$") || ch == cu("<") || ch == cu(">")) && i + 1 < s.count && s[i + 1] == cu("(") {
                var depth = 0
                var k = i + 1
                while k < s.count {
                    if s[k] == cu("(") {
                        depth += 1
                    } else if s[k] == cu(")") {
                        depth -= 1
                        if depth == 0 {
                            out.append(jsString(s[(i + 2)..<k]))
                            i = k
                            break
                        }
                    }
                    k += 1
                }
                i += 1
                continue
            }
            if ch == cu("`") {
                var end = i + 1
                while end < s.count && s[end] != cu("`") { end += 1 }
                if end >= s.count { break }
                out.append(jsString(s[(i + 1)..<end]))
                i = end
            }
            i += 1
        }
        return out
    }

    // MARK: folders

    private static let maxWriteDirs = 256
    /// Functions and loops run their body in another order than written.
    private static let reordering = re(#"^(for|while|until|select|repeat|function|[\w.:-]+\(\)\{?)$"#)

    /// Folders the command may stand in when it writes a file. The set only grows.
    private func writeDirs(_ segments: [CommandSegment], _ command: String, _ cwd: String?) -> WriteDirs {
        var known = cwd == nil ? [] : [paths.resolveFrom(cwd!, ".")]
        var seen = Set(known.map(\.u16))
        var unresolved = false
        let reordered = segments.contains { RiskEngine.reordering.test($0.argv.first ?? "") }

        outer: for seg in segments {
            let targets: [DirTarget] = seg.chdirs.map { dirTarget($0, command).map(DirTarget.path) ?? .unknown } + [cdTarget(seg, command)]
            for target in targets {
                if target.isAbsent { continue }
                guard let t = target.path, !(reordered && !t.jsStarts("/")) else {
                    unresolved = true
                    continue
                }
                let next = t.jsStarts("/") ? [t] : known.map { paths.resolveFrom($0, t) }
                for dir in next where seen.insert(dir.u16).inserted { known.append(dir) }
                if known.count > RiskEngine.maxWriteDirs {
                    unresolved = true
                    break outer
                }
            }
        }

        // For writes, standing anywhere inside a protected root also counts as standing at that root.
        let here = known
        for dir in here {
            if let root = paths.installRootOf(dir), !known.contains(where: { $0.jsEquals(root) }) { known.append(root) }
        }

        let scopes = reordered ? [:] : deleteScopes(segments, command, DeleteScope(dirs: here, unresolved: unresolved),
                                                     cwd == nil ? nil : paths.resolveFrom(cwd!, "."))
        return WriteDirs(known: known, here: here, unresolved: unresolved, scopes: scopes)
    }

    private static let nestedWrapper = re(#" -c$|^(watch|ssh|\$\(\))$"#)
    private static let relativeCd = re(#"^(\.\.?\/|\.\.$)"#)
    private static let cdHead = re(#"^\(*(cd|pushd)$"#)
    private static let cdOpen = re(#"^\(+(cd|pushd)(\s|$)"#)
    private static let leadingOpen = re(#"^[\s(]+"#)

    /// Delete scope of each piece when the written order is the run order.
    private func deleteScopes(_ segments: [CommandSegment], _ command: String, _ global: DeleteScope, _ cwd: String?) -> [ObjectIdentifier: DeleteScope] {
        var scopes: [ObjectIdentifier: DeleteScope] = [:]
        var chain: DeleteScope?
        var prev = ""
        let overflow = global.unresolved && !segments.contains { seg in
            cdTarget(seg, command).isUnknown || seg.chdirs.contains { dirTarget($0, command) == nil }
        }
        var unresolvedBefore = overflow
        var moved = false
        for seg in segments {
            if prev != "&&" && prev != "|" { chain = nil }
            let before = DeleteScope(dirs: global.dirs, unresolved: unresolvedBefore)
            var own = chain ?? before
            let nested = seg.wrappers.contains { RiskEngine.nestedWrapper.test($0) }
            for dir in seg.chdirs { own = enterDir(own, dirTarget(dir, command), replace: !nested) }
            scopes[ObjectIdentifier(seg)] = own

            let target = cdTarget(seg, command)
            let open = chain
            let current: String? = open != nil ? (open!.dirs.count == 1 && !open!.unresolved ? open!.dirs[0] : nil) : (moved ? nil : cwd)
            var absolute: String?
            if let t = target.path, t.jsStarts("/") {
                absolute = t
            } else if let t = target.path, let current, RiskEngine.relativeCd.test(cdOperand(seg)?.rest.first ?? "") {
                absolute = paths.resolveFrom(current, t)
            }
            let opensChain = absolute != nil && seg.wrappers.isEmpty && RiskEngine.cdHead.test(seg.argv.first ?? "")
                && (seg.grammar.isEmpty || RiskEngine.cdOpen.test(seg.raw))
                && seg.joiner == "&&" && prev != "|" && !hasParen(RiskEngine.leadingOpen.replaceFirst(seg.raw, ""))
            if opensChain, let absolute {
                chain = DeleteScope(dirs: [absolute], unresolved: false)
            } else if chain != nil && hasParen(seg.raw) {
                chain = nil
            } else if let c = chain, !target.isAbsent {
                chain = enterDir(c, target.path, replace: false)
            }
            if !target.isAbsent || !seg.chdirs.isEmpty { moved = true }
            if target.isUnknown || seg.chdirs.contains(where: { dirTarget($0, command) == nil }) { unresolvedBefore = true }
            prev = seg.joiner
        }
        return scopes
    }

    private func enterDir(_ scope: DeleteScope, _ target: String?, replace: Bool) -> DeleteScope {
        guard let target else { return DeleteScope(dirs: scope.dirs, unresolved: true) }
        let absolute = target.jsStarts("/")
        let next = absolute ? [target] : scope.dirs.map { paths.resolveFrom($0, target) }
        let dirs = replace ? next : orderedUnique(scope.dirs + next)
        if dirs.count > RiskEngine.maxWriteDirs { return DeleteScope(dirs: scope.dirs, unresolved: true) }
        return DeleteScope(dirs: dirs, unresolved: replace && absolute ? false : scope.unresolved)
    }

    /// A piece with a parenthesis outside quotes, `$(` and `<(` included.
    private func hasParen(_ raw: String) -> Bool {
        let s = raw.u16
        var quote: UInt16 = 0
        var i = 0
        while i < s.count {
            let ch = s[i]
            if ch == cu("\\") && quote != cu("'") { i += 2; continue }
            if quote != 0 {
                if ch == quote { quote = 0 }
                i += 1
                continue
            }
            if ch == cu("'") || ch == cu("\"") { quote = ch; i += 1; continue }
            if ch == cu("(") || ch == cu(")") { return true }
            i += 1
        }
        return false
    }

    private static let shellGrammar = re(#"^(\{|!|if|then|else|elif|while|until|do|[\w.:-]+\(\)\{?|\S*\))$"#)

    /// Write redirect targets, plus the target without a group's `)` glued to it.
    private func redirectWrites(_ seg: CommandSegment) -> [String] {
        let grammar = seg.grammar
        var excess = CommandTokenize.parenExcess(seg.raw) + grammar.filter { $0 == "(" }.count - grammar.filter { $0 == ")" }.count
        if excess <= 0 { return seg.redirectTargets }
        var trimmed: [String] = []
        for target in seg.redirectTargets.reversed() {
            var t = target
            while excess > 0 && t.jsLength > 1 && t.jsEnds(")") {
                t = t.jsSlice(0, -1)
                excess -= 1
            }
            if !t.jsEquals(target) { trimmed.append(t) }
        }
        return seg.redirectTargets + trimmed
    }

    /// Target of a folder change: absent when the piece does not change folder, unknown when it may change to
    /// a place that cannot be read here.
    private func cdTarget(_ seg: CommandSegment, _ command: String) -> DirTarget {
        guard let op = cdOperand(seg) else { return .absent }
        if op.head != "cd" && op.head != "pushd" { return .unknown }
        if op.rest.isEmpty { return op.head == "cd" ? .path(paths.normalize("~")) : .unknown }
        if op.rest.count > 1 { return .unknown }
        return dirTarget(op.rest[0], command).map(DirTarget.path) ?? .unknown
    }

    private static let leadingParens = re(#"^\(+"#)
    private static let cdFlags = re(#"^-[LPe@qs]+$"#)

    private func cdOperand(_ seg: CommandSegment) -> (head: String, rest: [String])? {
        var argv = seg.argv
        while true {
            if let first = argv.first, RiskEngine.shellGrammar.test(first) {
                argv.removeFirst()
            } else if argv.first == "function" {
                argv = Array(argv.dropFirst(2))
            } else if argv.first == "case" {
                argv = Array(argv.dropFirst(3))
            } else {
                break
            }
        }
        guard let first = argv.first else { return nil }
        let head = RiskEngine.leadingParens.replaceFirst(first, "")
        let args = Array(argv.dropFirst())
        if head == "popd" || head == "eval" || head == "source" || head == "." { return (head, []) }
        if head != "cd" && head != "pushd" { return nil }
        var i = 0
        while i < args.count && RiskEngine.cdFlags.test(args[i]) { i += 1 }
        if i < args.count && args[i] == "--" { i += 1 }
        return (head, Array(args[min(i, args.count)...]))
    }

    private static let unknownDir = re(#"^[-+]\d*$|^[~=]|[$`*?[{]"#)
    private static let cdpath = re("cdpath", "i")

    /// A normalized folder, or nil when it cannot be known.
    private func dirTarget(_ raw: String, _ command: String) -> String? {
        let target = paths.normalize(raw)
        if RiskEngine.unknownDir.test(target) { return nil }
        if !target.jsStarts("/") && RiskEngine.cdpath.test(command) { return nil }
        return target
    }

    /// A relative write target that, joined with one of the folders, lands in a forbidden place.
    private func relativeForbiddenWrite(_ seg: CommandSegment, _ dirs: WriteDirs, _ local: Bool) -> RiskVerdict? {
        for target in redirectWrites(seg) + namedWriteTargets(seg.argv) {
            let here = currentDirAlias(target)
            for candidate in (here.path.jsEquals(target) ? [target] : [here.path, target]) {
                if paths.normalize(candidate).jsStarts("/") { continue }
                if local && (dirs.unresolved || (here.previous && candidate.jsEquals(here.path))) {
                    return RiskVerdict(3, L("Writes to \(target) after a cd whose folder is unknown, so a protected folder cannot be ruled out. Write the target as an absolute path and the command is checked normally.",
                                        "Ghi vào \(target) sau một lệnh cd không xác định được thư mục, nên không loại trừ được thư mục được bảo vệ. Viết đích bằng đường dẫn tuyệt đối thì lệnh được xét bình thường."))
                }
                for dir in dirs.known {
                    let resolved = paths.resolveFrom(dir, candidate)
                    if paths.isForbiddenWrite(resolved) {
                        return RiskVerdict(3, L("Writes to \(target), that is \(resolved), a forbidden place.",
                                            "Ghi vào \(target), tức là \(resolved), nằm trong vùng cấm ghi."))
                    }
                }
            }
        }
        return nil
    }

    /// Deleting or moving what a protected root must keep, or opening its database to write.
    private func installDestroy(_ seg: CommandSegment, _ dirs: WriteDirs, _ local: Bool) -> RiskVerdict? {
        let name = commandName(seg.argv)
        let scope = dirs.scopes[ObjectIdentifier(seg)]
        var deleteDirs = dirs
        deleteDirs.known = scope?.dirs ?? dirs.here
        deleteDirs.unresolved = scope?.unresolved ?? dirs.unresolved
        let matches: (String) -> Bool = name == "find"
            ? { p in self.paths.isInstallDeleteTarget(p) && (!self.paths.isInstallContainer(p) || self.findMayTouchKept(seg.argv, p)) }
            : { p in self.paths.isInstallDeleteTarget(p) }
        for target in deleteTargets(name, seg.argv) {
            if let hit = installTargetHit(target, deleteDirs, local, matches, paths.mayBeInstallDeleteTarget) {
                return RiskVerdict(3, L("\(name) targets \(hit). That is a protected folder, or its data/, .db file or .env, so deleting or moving it loses data. Do it by hand if you need to.",
                                    "\(name) nhắm vào \(hit). Đây là thư mục được bảo vệ, hoặc data/, file .db hay .env của nó, nên xoá hay dời đi là mất dữ liệu. Cần thì bạn tự làm bằng tay."))
            }
        }
        if name == "find", let hit = findActionHit(seg.argv, deleteDirs, local) {
            return RiskVerdict(3, L("An action of find deletes or overwrites \(hit). That is something a protected folder must keep (the folder, data/, a .db file, .env, source or settings). Do it by hand if you need to.",
                                "Hành động của find xoá hay ghi đè \(hit). Đây là thứ cần giữ của một thư mục được bảo vệ (thư mục đó, data/, file .db, .env, mã nguồn hay cấu hình). Cần thì bạn tự làm bằng tay."))
        }
        if name == "sqlite3" && !sqliteReadonly(seg.argv) {
            for target in sqliteTargets(seg.argv) {
                if let hit = installTargetHit(target, dirs, local, paths.isInstallDb, paths.mayBeInstallDb) {
                    return RiskVerdict(3, L("sqlite3 opens \(hit) without -readonly. That is a protected database, so it may only be opened to read.",
                                        "sqlite3 mở \(hit) mà không có tuỳ chọn -readonly. Đây là DB được bảo vệ, nên chỉ được mở nó để đọc."))
                }
            }
        }
        return nil
    }

    private func installTargetHit(_ target: String, _ dirs: WriteDirs, _ local: Bool,
                                  _ matchesAbsolute: (String) -> Bool, _ mayMatchRelative: (String) -> Bool) -> String? {
        let here = currentDirAlias(target)
        if !here.path.jsEquals(target) {
            let p = paths.normalize(here.path)
            if here.previous {
                if local && mayMatchRelative(p) {
                    return L("\(target), below the folder before the last cd, which the classifier does not know",
                             "\(target), nằm dưới thư mục trước lần cd gần nhất mà bộ phân loại không biết")
                }
            } else if let hit = installTargetHitAt(here.path, dirs, local, matchesAbsolute, mayMatchRelative) {
                return target + hit.jsSlice(here.path.jsLength)
            }
        }
        return installTargetHitAt(target, dirs, local, matchesAbsolute, mayMatchRelative)
    }

    private func installTargetHitAt(_ target: String, _ dirs: WriteDirs, _ local: Bool,
                                    _ matchesAbsolute: (String) -> Bool, _ mayMatchRelative: (String) -> Bool) -> String? {
        let p = paths.normalize(target)
        if p.jsStarts("/") { return matchesAbsolute(p) ? target : nil }
        if local && dirs.unresolved && mayMatchRelative(p) {
            return L("\(target) after a cd whose folder is unknown", "\(target) sau một lệnh cd không xác định được thư mục")
        }
        for dir in dirs.known {
            let resolved = paths.resolveFrom(dir, target)
            if matchesAbsolute(resolved) { return L("\(target), that is \(resolved)", "\(target), tức là \(resolved)") }
        }
        return nil
    }

    private static let currentAlias = re(#"^(~\+|\$PWD|\$\{PWD\})(?=\/|$)"#)
    private static let previousAlias = re(#"^(~-|~[+-]?\d+|\$OLDPWD|\$\{OLDPWD\})(?=\/|$)"#)

    /// A target written through the current folder (`~+`, `$PWD`) or the previous one (`~-`, `$OLDPWD`).
    private func currentDirAlias(_ target: String) -> (path: String, previous: Bool) {
        if let m = RiskEngine.currentAlias.exec(target) { return ("." + target.jsSlice(m.length), false) }
        if let m = RiskEngine.previousAlias.exec(target) { return ("." + target.jsSlice(m.length), true) }
        return (target, false)
    }

    /// What a command deletes or moves away.
    private func deleteTargets(_ name: String, _ argv: [String]) -> [String] {
        switch name {
        case "rm", "unlink":
            return operands(argv)
        case "mv":
            let flag = argv.firstIndex { $0 == "-t" || $0 == "--target-directory" }
            let dest: String? = flag.flatMap { $0 + 1 < argv.count ? argv[$0 + 1] : nil }
            let rest = operands(argv).filter { dest == nil || !$0.jsEquals(dest!) }
            let viaFlag = flag != nil || argv.contains { $0.jsStarts("--target-directory=") }
            return viaFlag ? rest : Array(rest.dropLast())
        case "find":
            return findRemovesMatches(argv) ? findRoots(argv) : []
        default:
            return []
        }
    }

    private static let findExecPermissions: Set<String> = ["chmod", "chown", "chgrp"]

    private func findRemovesMatches(_ argv: [String]) -> Bool {
        if argv.contains("-delete") { return true }
        return findExecBlocks(argv).contains { block in
            let name = commandName(block.argv)
            return !block.argv.isEmpty && !isReadOnlyName(name) && !RiskEngine.findExecPermissions.contains(name)
        }
    }

    private func findDeletes(_ argv: [String]) -> Bool {
        if argv.contains("-delete") { return true }
        return argv.indices.contains { i in
            ["-exec", "-execdir", "-ok", "-okdir"].contains(argv[i]) && !isReadOnlyName(i + 1 < argv.count ? argv[i + 1] : "")
        }
    }

    private static let findHeadFlag = re(#"^-(H|L|P|O\d*|D)$"#)

    private func findRoots(_ argv: [String]) -> [String] {
        var i = 1
        while i < argv.count && RiskEngine.findHeadFlag.test(argv[i]) { i += argv[i] == "-D" ? 2 : 1 }
        let end = findExpressionStart(argv)
        let roots = i < end ? Array(argv[i..<end]) : []
        return roots.isEmpty ? ["."] : roots
    }

    private func findExpressionStart(_ argv: [String]) -> Int {
        var i = 1
        while i < argv.count && RiskEngine.findHeadFlag.test(argv[i]) { i += argv[i] == "-D" ? 2 : 1 }
        while i < argv.count && !argv[i].jsStarts("-") && !["(", ")", "!", ","].contains(argv[i]) { i += 1 }
        return i
    }

    private static let findNameTests: Set<String> = ["-name", "-iname", "-path", "-ipath", "-wholename", "-iwholename"]
    private static let findExecActions: Set<String> = ["-exec", "-execdir", "-ok", "-okdir"]

    /// Whether the expression of `find` may select something worth keeping when scanning from `root`, a folder
    /// containing protected roots.
    private func findMayTouchKept(_ argv: [String], _ root: String) -> Bool {
        var narrowed = false
        var i = findExpressionStart(argv)
        while i < argv.count {
            let a = argv[i]
            if RiskEngine.findExecActions.contains(a) {
                while i + 1 < argv.count && argv[i + 1] != ";" && argv[i + 1] != "+" { i += 1 }
                i += 2
                continue
            }
            if ["!", "-not", "-o", "-or", ",", "-regex", "-iregex"].contains(a) { return true }
            if RiskEngine.findNameTests.contains(a) {
                guard i + 1 < argv.count, !paths.findTestMayBeKept(a, argv[i + 1], root) else { return true }
                narrowed = true
                i += 1
            }
            i += 1
        }
        return !narrowed
    }

    private static let findFileActions: [String: Int] = ["-fprint": 1, "-fprint0": 1, "-fls": 1, "-fprintf": 2]
    private static let embeddedPath = re(#"(?:^|[\s'"=:(,;])((?:~\/|\/)[^\s'"`;,()?]+)"#)

    private func findActionTargets(_ argv: [String]) -> (here: [String], inMatchDir: [String], writes: [String]) {
        var here: [String] = [], inMatchDir: [String] = [], writes: [String] = []
        var i = findExpressionStart(argv)
        while i < argv.count {
            let a = argv[i]
            if let files = RiskEngine.findFileActions[a] {
                if i + 1 < argv.count { writes.append(argv[i + 1]) }
                i += files + 1
                continue
            }
            if !RiskEngine.findExecActions.contains(a) { i += 1; continue }
            var end = i + 1
            while end < argv.count && argv[end] != ";" && argv[end] != "+" { end += 1 }
            let block = Array(argv[(i + 1)..<end])
            let inDir = a == "-execdir" || a == "-okdir"
            if let first = block.first, !isReadOnlyName(first) {
                let permissions = RiskEngine.findExecPermissions.contains(commandName([first]))
                for arg in block.dropFirst() {
                    if arg.jsStarts("{}/") {
                        inMatchDir.append("." + arg.jsSlice(2))
                    } else if arg != "{}" && !arg.jsStarts("-") {
                        if inDir { inMatchDir.append(arg) } else if !permissions || paths.normalize(arg).jsStarts("/") { here.append(arg) }
                    }
                    for m in RiskEngine.embeddedPath.matchAll(arg) where !m[1]!.jsEquals(arg) { here.append(m[1]!) }
                }
            }
            i = end + 1
        }
        return (here, inMatchDir, writes)
    }

    private func isInstallForbiddenWrite(_ p: String) -> Bool { paths.installRootOf(p) != nil && paths.isForbiddenWrite(p) }

    private func findActionHit(_ argv: [String], _ dirs: WriteDirs, _ local: Bool) -> String? {
        let t = findActionTargets(argv)
        if t.here.isEmpty && t.inMatchDir.isEmpty && t.writes.isEmpty { return nil }
        let starts = findRoots(argv).flatMap { root -> [String] in
            let here = currentDirAlias(root).path
            let p = paths.normalize(here)
            return p.jsStarts("/") ? [p] : dirs.known.map { paths.resolveFrom($0, here) }
        }
        for target in t.here {
            if let hit = installTargetHit(target, dirs, local, paths.isInstallDeleteTarget, paths.mayBeInstallDeleteTarget) { return hit }
        }
        for target in t.writes {
            if let hit = installTargetHit(target, dirs, false, isInstallForbiddenWrite, { _ in false }) { return hit }
        }
        let container = starts.first { paths.isInstallContainer($0) }
        let inside = starts.first { paths.installRootOf($0) != nil }
        var startDirs = dirs
        startDirs.known = starts
        for target in t.inMatchDir {
            if let hit = installTargetHit(target, startDirs, local, paths.isInstallDeleteTarget, paths.mayBeInstallDeleteTarget) { return hit }
            let p = paths.normalize(target)
            if p.jsStarts("/") || !paths.mayBeInstallDeleteTarget(target) { continue }
            if let container {
                return L("\(target) in the folder of a matched file below \(container)", "\(target) trong thư mục của file khớp dưới \(container)")
            }
            if let inside, p.jsStarts("..") {
                return L("\(target) in the folder of a matched file below \(inside)", "\(target) trong thư mục của file khớp dưới \(inside)")
            }
        }
        return nil
    }

    private static let findMatch = "/find-match"

    /// The `-exec`, `-execdir`, `-ok`, `-okdir` blocks of `find`, each checked as a command.
    private func findBlockHit(_ seg: CommandSegment, _ dirs: WriteDirs, _ local: Bool, _ depth: Int) -> RiskVerdict? {
        if commandName(seg.argv) != "find" || depth > 4 { return nil }
        let scope = dirs.scopes[ObjectIdentifier(seg)] ?? DeleteScope(dirs: dirs.here, unresolved: dirs.unresolved)
        for block in findExecBlocks(seg.argv) {
            if block.argv.isEmpty { continue }
            let text = block.argv.map { a in
                "'" + a.jsReplacingAll("{}", RiskEngine.findMatch).jsReplacingAll("'", "'\\''") + "'"
            }.joined(separator: " ")
            let parts = CommandTokenize.tokenize(text).map { b -> CommandSegment in
                let c = b.copy()
                c.wrappers = seg.wrappers + ["find " + block.action] + b.wrappers
                c.envAssignments = seg.envAssignments + b.envAssignments
                c.sshHost = seg.sshHost
                return c
            }
            let moves = parts.contains { !cdTarget($0, text).isAbsent || !$0.chdirs.isEmpty }
            var own = scope
            var container = false
            if block.action == "-execdir" || block.action == "-okdir" {
                let starts = findRoots(seg.argv).flatMap { root -> [String] in
                    let here = paths.normalize(currentDirAlias(root).path)
                    return here.jsStarts("/") ? [here] : scope.dirs.map { paths.resolveFrom($0, here) }
                }
                container = starts.contains { paths.isInstallContainer($0) }
                own = DeleteScope(dirs: starts, unresolved: scope.unresolved)
            }
            let unresolved = own.unresolved || moves
            let roots = own.dirs.compactMap { paths.installRootOf($0) }
            let known = orderedUnique(own.dirs + roots + (container ? paths.roots : []))
            let hereDirs = container ? own.dirs + paths.roots : own.dirs
            var scopes: [ObjectIdentifier: DeleteScope] = [:]
            for b in parts { scopes[ObjectIdentifier(b)] = DeleteScope(dirs: hereDirs, unresolved: unresolved) }
            let blockDirs = WriteDirs(known: known, here: hereDirs, unresolved: unresolved, scopes: scopes)
            for b in parts {
                let hit = relativeForbiddenWrite(b, blockDirs, local) ?? installDestroy(b, blockDirs, local)
                    ?? substitutedCode(b) ?? findBlockHit(b, blockDirs, local, depth + 1)
                let c = hit ?? classifySegment(b, false)
                if c.tier == 3 {
                    return RiskVerdict(3, L("The \(block.action) block of find: \(c.reason)", "Khối \(block.action) của find: \(c.reason)"))
                }
            }
        }
        return nil
    }

    private func findExecBlocks(_ argv: [String]) -> [(action: String, argv: [String])] {
        var out: [(action: String, argv: [String])] = []
        var i = findExpressionStart(argv)
        while i < argv.count {
            let a = argv[i]
            if let files = RiskEngine.findFileActions[a] {
                i += files + 1
                continue
            }
            if !RiskEngine.findExecActions.contains(a) { i += 1; continue }
            var end = i + 1
            while end < argv.count && argv[end] != ";" && argv[end] != "+" { end += 1 }
            out.append((a, Array(argv[(i + 1)..<end])))
            i = end + 1
        }
        return out
    }

    private static let sqliteOpen = re(#"(^|[\s;])\.open\b"#)
    private static let fileScheme = re(#"^file:"#, "i")
    private static let queryTail = re(#"\?.*$"#)
    private static let sqlitePath = re(#"(?:^|[\s'"=:(,])((?:~\/|\/)[^\s'"`;,()?]+)"#)

    private func sqliteReadonly(_ argv: [String]) -> Bool {
        let args = argv.dropFirst()
        if !args.contains(where: { $0 == "-readonly" || $0 == "--readonly" }) { return false }
        return !args.contains { $0 == "-init" || $0 == "--init" || RiskEngine.sqliteOpen.test($0) }
    }

    private func sqliteTargets(_ argv: [String]) -> [String] {
        var out: [String] = []
        for a in argv.dropFirst() {
            if !a.jsStarts("-") { out.append(RiskEngine.queryTail.replaceFirst(RiskEngine.fileScheme.replaceFirst(a, ""), "")) }
            for m in RiskEngine.sqlitePath.matchAll(a) { out.append(m[1]!) }
        }
        return out
    }

    // MARK: one piece

    private func classifySegment(_ seg: CommandSegment, _ stdinFed: Bool) -> RiskVerdict {
        let raw = seg.raw

        if seg.unparseable {
            return RiskVerdict(2, L("The command cannot be parsed with certainty, so it needs your approval.",
                                "Không phân tích chắc chắn được chuỗi lệnh, nên mặc định phải duyệt."), raw)
        }
        if seg.argv.isEmpty {
            if let environment = t3Environment(seg) { return environment.with(raw) }
            if RiskEngine.cloudMetadata.contains(where: { $0.test(raw) }) { return RiskVerdict(3, RiskEngine.metadataReason, raw) }
            return RiskVerdict(2, L("No command can be found in this piece.", "Không xác định được lệnh trong đoạn này."), raw)
        }

        for r in rules.extraDeny where r.test(raw) {
            return RiskVerdict(3, L("Matches an extra deny rule (\(r.source)).", "Khớp luật extra_deny (\(r.source))."), raw)
        }

        if let destructive = checkDestructive(seg, stdinFed) { return destructive.with(raw) }

        for target in redirectWrites(seg) where paths.isForbiddenWrite(target) {
            return RiskVerdict(3, L("Overwrites the system file \(target).", "Ghi đè file hệ thống \(target)."), raw)
        }
        for target in namedWriteTargets(seg.argv) where paths.isForbiddenWrite(target) {
            return RiskVerdict(3, L("Overwrites the system file \(target).", "Ghi đè file hệ thống \(target)."), raw)
        }
        for target in seg.readTargets where paths.isSensitiveRead(target) {
            return RiskVerdict(2, L("Reads the sensitive path \(target) through stdin.", "Đọc đường dẫn nhạy cảm \(target) qua stdin."), raw)
        }

        // Only tier 1 and tier 2 from here on: extraAllow never lifts a tier 3 command.
        let allowed = rules.extraAllow.contains { $0.test(raw) }

        if allowed, let pinned = unliftableHttp(seg.argv) {
            return RiskVerdict(2, L("An allow rule cannot lift a command using \(pinned): that flag loads the URL, method or body from a place the classifier cannot read.",
                                "extra_allow không cho qua được lệnh dùng tuỳ chọn \(pinned): tuỳ chọn này lấy URL, method hay body từ chỗ bộ phân loại không đọc được."), raw)
        }
        if allowed, let configVar = httpConfigEnv(seg) {
            return RiskVerdict(2, L("An allow rule cannot lift a command that sets \(configVar): it moves where \(commandName(seg.argv)) loads its config file, which can set the URL, method or body.",
                                "extra_allow không cho qua được lệnh gán \(configVar): biến này đổi chỗ \(commandName(seg.argv)) nạp file cấu hình, mà file đó đặt được URL, method hay body."), raw)
        }

        if !seg.redirectTargets.isEmpty && !allowed {
            let files = seg.redirectTargets.joined(separator: ", ")
            return RiskVerdict(2, L("Writes to the file \(files).", "Ghi vào file \(files)."), raw)
        }

        if allowed { return RiskVerdict(1, L("Matches an allow rule.", "Khớp extra_allow."), raw) }

        let unknownEnv = seg.envAssignments.filter { v in !RiskEngine.safeEnvAssignments.contains { $0.test(v) } }
        if !unknownEnv.isEmpty {
            let names = unknownEnv.joined(separator: ", ")
            return RiskVerdict(2, L("Sets the variable \(names) before the command, so it may not stay read-only.",
                                "Đặt biến môi trường \(names) trước lệnh, nên không chắc lệnh giữ nguyên hành vi chỉ đọc."), raw)
        }

        if let flaggedEnv = seg.wrappers.first(where: { $0.jsStarts("env -") }) {
            return RiskVerdict(2, L("Runs through `\(flaggedEnv)`, which changes the environment, folder or arguments of the command, so it needs your approval.",
                                "Chạy qua `\(flaggedEnv)`, tức là đổi môi trường, thư mục hay đối số của lệnh, nên cần bạn duyệt."), raw)
        }

        if !seg.grammar.isEmpty {
            let g = seg.grammar.joined(separator: " ")
            return RiskVerdict(2, L("The command sits inside a group or after a shell keyword (\(g)), so it needs your approval.",
                                "Lệnh nằm trong dấu ngoặc nhóm hay sau từ khoá shell (\(g)), nên cần bạn duyệt."), raw)
        }

        if seg.wrappers.contains("sudo") || seg.wrappers.contains("doas") {
            return RiskVerdict(2, L("Runs with sudo, that is with admin rights.", "Chạy bằng sudo, tức là thao tác với quyền quản trị."), raw)
        }
        if seg.wrappers.contains("ssh") {
            let host = (seg.sshHost ?? "").isEmpty ? "" : " (\(seg.sshHost!))"
            return RiskVerdict(2, L("Runs a command on another machine through ssh\(host).", "Chạy lệnh trên máy khác qua ssh\(host)."), raw)
        }
        if seg.wrappers.contains("docker exec") {
            return RiskVerdict(2, L("Runs a command inside a running container.", "Chạy lệnh bên trong container đang chạy."), raw)
        }

        if let readOnly = checkReadOnly(seg, stdinFed) { return readOnly.with(raw) }

        return RiskVerdict(2, L("`\(seg.argv[0])` is not in the read-only tables, so it needs your approval.",
                            "Lệnh `\(seg.argv[0])` không nằm trong bảng chỉ đọc, nên cần bạn duyệt."), raw)
    }

    // MARK: tier 3

    static var metadataReason: String {
        L("Calls a cloud metadata endpoint, which returns the server's temporary IAM credentials.",
          "Gọi tới điểm cuối metadata của cloud, nơi trả về credential IAM tạm thời của máy chủ.")
    }

    private static let samePath = re(#"^PATH=("?)\$(PATH|\{PATH\})\1$"#)

    /// Every PATH assignment of the piece keeps the old value, after an `env` with flags.
    private func keepsPath(_ seg: CommandSegment) -> Bool {
        if !seg.wrappers.contains(where: { $0.jsStarts("env -") }) { return false }
        let words = shellWords(seg.raw)
        let envAt = words.indices.first { i in commandName([words[i]]) == "env" && (i + 1 < words.count ? words[i + 1] : "").jsStarts("-") }
        let pathAt = words.indices.filter { words[$0].jsStarts("PATH=") }
        let assigned = seg.envAssignments.filter { $0 == "PATH" }.count
        guard let envAt else { return false }
        return pathAt.count >= assigned && pathAt.allSatisfy { $0 > envAt && RiskEngine.samePath.test(words[$0]) }
    }

    private func t3Environment(_ seg: CommandSegment) -> RiskVerdict? {
        let same = seg.envAssignments.contains("PATH") && keepsPath(seg)
        guard let varName = seg.envAssignments.first(where: { v in
            RiskEngine.t3EnvAssignments.contains { $0.test(v) } && !(v == "PATH" && same)
        }) else { return nil }
        return RiskVerdict(3, L("Sets \(varName) before the command: it loads or runs code chosen by the caller, so the command is no longer read-only.",
                            "Gán biến môi trường \(varName) trước lệnh: biến này nạp hoặc chạy mã do người gọi chỉ định, nên lệnh phía sau không còn là lệnh chỉ đọc."))
    }

    private static let httpConfigEnvNames: Set<String> = ["CURL_HOME", "XDG_CONFIG_HOME", "HOME", "WGETRC"]

    private func httpConfigEnv(_ seg: CommandSegment) -> String? {
        let name = commandName(seg.argv)
        if name != "curl" && name != "wget" { return nil }
        return seg.envAssignments.first { RiskEngine.httpConfigEnvNames.contains($0) }
    }

    private func checkDestructive(_ seg: CommandSegment, _ stdinFed: Bool) -> RiskVerdict? {
        if seg.argv.contains(where: { a in RiskEngine.cloudMetadata.contains { $0.test(a) } }) { return RiskVerdict(3, RiskEngine.metadataReason) }
        if let approval = selfApproval(seg, stdinFed) { return approval }
        if let environment = t3Environment(seg) { return environment }
        let canon = canonicalize(seg.argv)
        for variant in canon.variants where variant.id != canon.primary.id {
            if let hit = destructiveOn(seg, variant.argv) { return hit }
        }
        return destructiveOn(seg, canon.primary.argv)
    }

    // MARK: subcommands

    private struct Scan {
        var index: Int
        var ambiguous: Bool
        var candidates: [Int]
    }

    private func subcommandIndex(_ argv: [String], _ from: Int, _ flagsWithValue: Set<String>, _ boolFlags: Set<String> = []) -> Scan {
        var i = from
        var ambiguous = false
        var candidates: [Int] = []
        while i < argv.count {
            let a = argv[i]
            if a == "--" { candidates.append(i + 1); return Scan(index: i + 1, ambiguous: ambiguous, candidates: candidates) }
            if !a.jsStarts("-") { candidates.append(i); return Scan(index: i, ambiguous: ambiguous, candidates: candidates) }
            if a.jsIncludes("=") { i += 1; continue }
            if boolFlags.contains(a) { i += 1; continue }
            if flagsWithValue.contains(a) { i += 2; continue }
            ambiguous = true
            if i + 2 < argv.count && !argv[i + 2].jsStarts("-") { candidates.append(i + 2) }
            i += 1
        }
        return Scan(index: i, ambiguous: ambiguous, candidates: candidates)
    }

    /// An argv with an identity, to tell the primary reading apart from the other readings like the original.
    private struct Reading {
        let id: Int
        let argv: [String]
    }

    private struct Canonical {
        var primary: Reading
        var variants: [Reading]
        var ambiguous: Bool
    }

    /// Brings argv to `command subcommand …` by removing global flags at the head.
    private func canonicalize(_ argv: [String]) -> Canonical {
        var nextID = 1
        func fresh(_ v: [String]) -> Reading { defer { nextID += 1 }; return Reading(id: nextID, argv: v) }
        let original = Reading(id: 0, argv: argv)
        guard let head = argv.first else { return Canonical(primary: original, variants: [original], ambiguous: false) }
        let name = CommandTokenize.commandBase(head)

        if name == "docker-compose" || name == "podman-compose" {
            return canonicalize([name == "docker-compose" ? "docker" : "podman", "compose"] + argv.dropFirst())
        }

        guard let globals = RiskEngine.globalFlagValues[name] else { return Canonical(primary: original, variants: [original], ambiguous: false) }

        let scan = subcommandIndex(argv, 1, globals, RiskEngine.globalBoolFlags[name] ?? [])
        func build(_ i: Int) -> Reading { i > 1 ? fresh([argv[0]] + argv.dropFirst(i)) : original }
        var primary = build(scan.index)
        var seen = Set<Int>()
        var variants = ([scan.index] + scan.candidates).filter { seen.insert($0).inserted }.map(build)
        var ambiguous = scan.ambiguous

        if (name == "docker" || name == "podman") && primary.argv.count > 1 && primary.argv[1] == "compose" {
            func buildInner(_ src: Reading, _ i: Int) -> Reading { i > 2 ? fresh([src.argv[0], "compose"] + src.argv.dropFirst(i)) : src }
            let inner = subcommandIndex(primary.argv, 2, RiskEngine.composeFlagValues)
            primary = buildInner(primary, inner.index)
            variants = variants.map { v in
                v.argv.count > 1 && v.argv[1] == "compose" ? buildInner(v, subcommandIndex(v.argv, 2, RiskEngine.composeFlagValues).index) : v
            }
            variants.append(primary)
            ambiguous = ambiguous || inner.ambiguous
        }
        return Canonical(primary: primary, variants: variants, ambiguous: ambiguous)
    }

    // MARK: requests to the approval route

    private static let httpCommands: Set<String> = ["curl", "wget", "http", "https"]

    private func selfApproval(_ seg: CommandSegment, _ stdinFed: Bool) -> RiskVerdict? {
        let parallel = commandName(seg.argv) == "parallel" ? parallelHttp(seg.argv) : nil
        let name = parallel?.name ?? commandName(seg.argv)
        if !RiskEngine.httpCommands.contains(name) { return nil }
        let rest = parallel?.rest ?? Array(seg.argv.dropFirst())
        if let target = approvalTarget(rest) {
            return RiskVerdict(3, L("Request to \(target), the approval route /api/approvals/. A command may not approve a pending request itself, not even one of another call or session.",
                                "Request tới \(target), tức là route duyệt /api/approvals/. Lệnh không được tự duyệt yêu cầu đang chờ, kể cả yêu cầu của tool call hay phiên khác."))
        }
        guard let mutation = httpMutation(name, rest, stdinFed, bodyOnly: true) else { return nil }
        let fed: String? = parallel != nil ? "parallel" : seg.wrappers.first { $0 == "xargs" }
        if let fed {
            return RiskVerdict(3, L("Request that \(mutation) runs under \(fed), so the URL is inserted at run time and the approval route /api/approvals/ cannot be ruled out. Write the URL out and the command is checked normally.",
                                "Request \(mutation) chạy dưới \(fed), nên URL được chèn vào lúc chạy và không loại trừ được route duyệt /api/approvals/. Viết URL bằng chữ trong lệnh thì lệnh được xét bình thường."))
        }
        if httpUrlTokens(name, rest).isEmpty {
            return RiskVerdict(3, L("Request that \(mutation) with no URL written in the command, so the approval route /api/approvals/ cannot be ruled out. Write the URL out and the command is checked normally.",
                                "Request \(mutation) mà không có URL nào viết trong lệnh, nên không loại trừ được route duyệt /api/approvals/. Viết URL bằng chữ thì lệnh được xét bình thường."))
        }
        guard let runtime = runtimeUrl(name, rest) else { return nil }
        return RiskVerdict(3, L("Request that \(mutation) to \(runtime), a path made at run time, so the approval route /api/approvals/ cannot be ruled out. Write the URL out and the command is checked normally.",
                            "Request \(mutation) tới \(runtime), đường dẫn sinh lúc chạy nên không loại trừ được route duyệt /api/approvals/. Viết URL bằng chữ thì lệnh được xét bình thường."))
    }

    private func parallelHttp(_ argv: [String]) -> (name: String, rest: [String])? {
        var i = 1
        while i < argv.count {
            let a = argv[i]
            if a.jsStarts(":::") { break }
            let words = a.utf16.contains(where: jsIsSpace) ? CommandTokenize.splitArgv(a).argv : [a]
            if let k = words.firstIndex(where: { RiskEngine.httpCommands.contains(commandName([$0])) }) {
                let end = argv.indices.first { $0 > i && argv[$0].jsStarts(":::") }
                let tail = words.count > 1 ? Array(words[(k + 1)...]) : Array(argv[(i + 1)..<(end ?? argv.count)])
                return (commandName([words[k]]), tail)
            }
            i += 1
        }
        return nil
    }

    private static let runtimeURL = re(#"[$`]|\{\{"#)
    private static let queryOrFragment = re(#"[?#]"#)

    private func runtimeUrl(_ name: String, _ rest: [String]) -> String? {
        for url in httpUrlTokens(name, rest) {
            let cut = RiskEngine.queryOrFragment.search(url)
            if RiskEngine.runtimeURL.test(cut == -1 ? url : url.jsSlice(0, cut)) { return url }
        }
        return nil
    }

    private static let letters = re(#"^[a-z]+$"#, "i")

    private func httpUrlTokens(_ name: String, _ rest: [String]) -> [String] {
        let tool = name == "https" ? "http" : name
        if tool == "http" {
            let positionals = httpiePositionals(rest)
            let url: String? = positionals.count >= 2 && RiskEngine.letters.test(positionals[0]) ? positionals[1] : positionals.first
            return url.map { [$0] } ?? []
        }
        let flags = RiskEngine.httpFlags[tool]!
        var out: [String] = []
        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            if a == "--" {
                out += rest[(i + 1)...]
                break
            }
            if a.jsStarts("--") {
                let eq = a.jsIndexOf("=")
                let flag = eq == -1 ? a : a.jsSlice(0, eq)
                let glued: String? = eq == -1 ? nil : a.jsSlice(eq + 1)
                if tool == "curl" && (flag == "--url" || flag == "--request-target") {
                    out.append(glued ?? (i + 1 < rest.count ? rest[i + 1] : ""))
                }
                if glued == nil && flags.longValue.contains(flag) { i += 1 }
                continue
            }
            if a.jsStarts("-") && a.jsLength > 1 {
                let u = a.u16
                for j in 1..<u.count where flags.shortValue.contains(u[j]) {
                    if j == u.count - 1 { i += 1 }
                    break
                }
                continue
            }
            out.append(a)
        }
        return out
    }

    /// curl and wget flags that load the URL, method or body from a file or a config command.
    private func unliftableHttp(_ argv: [String]) -> String? {
        let name = commandName(argv)
        if name != "curl" && name != "wget" { return nil }
        let shortPinned = (name == "curl" ? "K" : "ie").u16
        let longPinned: [(String, Int)] = name == "curl" ? [("--config", 6)] : [("--input-file", 5), ("--execute", 5), ("--config", 6)]
        let shortValue = RiskEngine.httpFlags[name]!.shortValue
        for a in argv.dropFirst() {
            if a == "--" { break }
            if a.jsStarts("--") {
                let flag = a.jsSplit("=")[0]
                if longPinned.contains(where: { flag.jsLength >= $0.1 && $0.0.jsStarts(flag) }) { return flag }
                continue
            }
            if !a.jsStarts("-") { continue }
            let u = a.u16
            for j in 1..<max(u.count, 1) {
                if shortPinned.contains(u[j]) { return "-" + jsString([u[j]]) }
                if shortValue.contains(u[j]) { break }
            }
        }
        return nil
    }

    private static let approvalRoute = re(#"^\/api\/approvals\/"#)

    private func approvalTarget(_ rest: [String]) -> String? {
        for a in rest {
            let eq = a.jsIndexOf("=")
            let values = a.jsStarts("-") && eq != -1 ? [a, a.jsSlice(eq + 1)] : [a]
            if values.contains(where: { requestPaths($0).contains { RiskEngine.approvalRoute.test($0) } }) { return a }
        }
        return nil
    }

    private static let schemePrefix = re(#"^[a-z][a-z0-9+.-]*:\/\/"#)
    private static let hostLike = re(#"^[^\s"'=<>/]*\/"#)
    private static let braces = re(#"[{}[\]]"#)

    /// Every path a server may receive when `token` is a URL, with or without scheme, or a request target.
    private func requestPaths(_ token: String) -> [String] {
        var u = token.u16.map { $0 == cu("\\") ? cu("/") : $0 }
        for _ in 0..<2 {
            var out: [UInt16] = []
            var i = 0
            func hexValue(_ c: UInt16) -> UInt16? {
                if jsIsDigit(c) { return c - 48 }
                if c >= 65 && c <= 70 { return c - 55 }
                if c >= 97 && c <= 102 { return c - 87 }
                return nil
            }
            while i < u.count {
                if u[i] == cu("%"), i + 2 < u.count, let h = hexValue(u[i + 1]), let l = hexValue(u[i + 2]) {
                    out.append(h * 16 + l)
                    i += 3
                } else {
                    out.append(u[i])
                    i += 1
                }
            }
            u = out
        }
        var s = jsString(u).jsLower
        if let scheme = RiskEngine.schemePrefix.exec(s) {
            s = s.jsSlice(scheme.length)
        } else if !RiskEngine.hostLike.test(s) {
            return []
        }
        let slash = s.jsIndexOf("/")
        if slash == -1 { return [] }
        s = s.jsSlice(slash)
        return (expandUrlGlobs(s) + [RiskEngine.braces.replaceAll(s, "")]).map(withoutDotSegments)
    }

    private static let urlGlob = re(#"\{([^{}]*)\}|\[([^[\]]*)\]"#)

    private func expandUrlGlobs(_ s: String) -> [String] {
        var out = [s]
        for _ in 0..<8 {
            var changed = false
            out = Array(out.flatMap { v -> [String] in
                guard let m = RiskEngine.urlGlob.exec(v) else { return [v] }
                changed = true
                let alternatives = m[1].map { $0.jsSplit(",") } ?? globRange(m[2]!)
                return alternatives.map { v.jsSlice(0, m.index) + $0 + v.jsSlice(m.index + m.length) }
            }.prefix(64))
            if !changed { break }
        }
        return out
    }

    private static let afterDash = re(#"-.*$"#)

    /// Values of a URL glob range `[a-z]`; a multi-digit range takes its first point only.
    private func globRange(_ spec: String) -> [String] {
        let u = spec.u16
        var ok = u.count >= 3 && !jsIsLineTerminator(u[0]) && u[1] == cu("-") && !jsIsLineTerminator(u[2])
        if ok && u.count > 3 {
            ok = u[3] == cu(":") && u.count > 4 && u[4...].allSatisfy(jsIsDigit)
        }
        if !ok { return [RiskEngine.afterDash.replaceFirst(spec, "")] }
        let from = Int(u[0]), to = Int(u[2])
        if to < from || to - from > 62 { return [jsString([u[0]])] }
        return (from...to).map { jsString([UInt16($0)]) }
    }

    private static let dotTail = re(#"\/(\.{1,2})?$"#)

    private func withoutDotSegments(_ path: String) -> String {
        let cut = RiskEngine.queryOrFragment.search(path)
        let p = cut == -1 ? path : path.jsSlice(0, cut)
        var parts: [String] = []
        for part in p.jsSplit("/") {
            if part.isEmpty || part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() } } else { parts.append(part) }
        }
        let trailing = !parts.isEmpty && RiskEngine.dotTail.test(p)
        return "/" + parts.joined(separator: "/") + (trailing ? "/" : "")
    }

    // MARK: writes

    /// Commands that `find -exec` may run while only reading.
    private static let findExecReaders: Set<String> = [
        "cat", "head", "tail", "grep", "egrep", "fgrep", "rg", "wc", "stat", "file", "ls", "echo",
        "printf", "md5sum", "sha1sum", "sha256sum", "shasum", "du", "realpath", "basename", "dirname",
        "strings", "xxd", "od", "diff", "cmp", "test", "true", "false",
        "zcat", "zgrep", "bzcat", "bzgrep", "xzcat", "xzgrep",
    ]

    /// sed writes through `-i`, the `w` command (alone or as the flag of `s///w`) and GNU's `e`.
    private static let sedScriptWrites = re(#"(^|[;{}\n/0-9$,])\s*[wWeE]([\s;}]|$)"#)
    private static let inPlace = re(#"^--in-place(=|$)"#)

    private func sedWrites(_ argv: [String]) -> Bool {
        for a in argv.dropFirst() {
            if a == "--" { continue }
            if a.jsStarts("--") {
                if RiskEngine.inPlace.test(a) { return true }
                let eq = a.jsIndexOf("=")
                if eq >= 0 && RiskEngine.sedScriptWrites.test(a.jsSlice(eq + 1)) { return true }
                continue
            }
            if a.jsStarts("-") && a.jsLength > 1 {
                if a.jsSlice(1).jsSplit("=")[0].jsIncludes("i") { return true }
                continue
            }
            if RiskEngine.sedScriptWrites.test(a) { return true }
        }
        return false
    }

    private static let awkCodeFlag = re(#"^(-f|--file|-i|--include)(=|$)"#)
    private static let awkEscape = re(#"\b(system|getline|ENVIRON)\b|close\s*\(|\/dev\/"#)
    private static let awkPrint = re(#"\bprintf?\b"#)

    /// awk runs shell commands and writes files; only plain filtering stays read-only.
    private func awkEscapes(_ argv: [String]) -> Bool {
        let args = argv.dropFirst()
        if args.filter({ $0.jsStarts("-") }).contains(where: { RiskEngine.awkCodeFlag.test($0) }) { return true }
        let program = args.filter { !$0.jsStarts("-") }.joined(separator: "\n")
        if RiskEngine.awkEscape.test(program) { return true }
        if program.jsIncludes("|") { return true }
        if program.jsIncludes(">>") { return true }
        if program.jsIncludes(">") && RiskEngine.awkPrint.test(program) { return true }
        return false
    }

    private static let perlInPlace = re(#"^-[a-zA-Z]*i"#)

    /// Write targets a command takes as arguments rather than through a redirect.
    private func namedWriteTargets(_ argv: [String]) -> [String] {
        guard let head = argv.first else { return [] }
        let name = CommandTokenize.commandBase(head)
        let rest = operands(argv)
        switch name {
        case "cp", "mv", "install", "ln", "rsync":
            return rest.count >= 2 ? [rest[rest.count - 1]] : []
        case "tee", "truncate", "touch", "chmod", "chown", "chgrp", "shred":
            return rest
        case "dd":
            return argv.filter { $0.jsStarts("of=") }.map { $0.jsSlice(3) }
        case "sudoedit":
            return Array(argv.dropFirst())
        case "sed":
            return sedWrites(argv) ? Array(rest.dropFirst()) : []
        case "perl", "ruby":
            return argv.dropFirst().contains(where: { RiskEngine.perlInPlace.test($0) }) ? rest : []
        case "curl":
            return curlOutputs(Array(argv.dropFirst())).files
        case "wget":
            return wgetOutputs(Array(argv.dropFirst()))
        case "find":
            return argv.indices.compactMap { i in RiskEngine.findFileActions[argv[i]] != nil && i + 1 < argv.count ? argv[i + 1] : nil }
        default:
            return []
        }
    }

    private func isStdout(_ t: String) -> Bool { t == "-" || t == "/dev/null" || t == "/dev/stdout" }

    /// Files curl writes: `-o`, `--output` (not stdout), and names taken from URLs with `-O`.
    private func curlOutputs(_ rest: [String]) -> (files: [String], writes: Bool) {
        let flags = RiskEngine.httpFlags["curl"]!
        var outputs: [String] = []
        var remote = false
        var dir: String?
        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            if a == "--" { break }
            if a.jsStarts("--") {
                let eq = a.jsIndexOf("=")
                let flag = eq == -1 ? a : a.jsSlice(0, eq)
                let value: String? = eq == -1 ? (i + 1 < rest.count ? rest[i + 1] : nil) : a.jsSlice(eq + 1)
                if flag == "--remote-name" || flag == "--remote-name-all" {
                    remote = true
                } else if flag == "--output", let value {
                    outputs.append(value)
                } else if flag == "--output-dir", let value {
                    dir = value
                }
                if eq == -1 && flags.longValue.contains(flag) { i += 1 }
                continue
            }
            if !a.jsStarts("-") || a.jsLength == 1 { continue }
            let u = a.u16
            for j in 1..<u.count {
                let c = u[j]
                if c == cu("O") { remote = true; continue }
                if !flags.shortValue.contains(c) { continue }
                let glued = j < u.count - 1
                let value: String? = glued ? jsString(u[(j + 1)...]) : (i + 1 < rest.count ? rest[i + 1] : nil)
                if c == cu("o"), let value { outputs.append(value) }
                if !glued { i += 1 }
                break
            }
        }
        var files = outputs.filter { !isStdout($0) }
        if remote { files += httpUrlTokens("curl", rest).flatMap { remoteNames($0, wget: false) } }
        let placed = dir.map { d in files.map { paths.normalize($0).jsStarts("/") ? $0 : d + "/" + $0 } } ?? files
        return (placed, remote || !files.isEmpty)
    }

    /// Files wget writes: `-O`, or names taken from URLs under `-P`; log files of `-o`, `-a`.
    private func wgetOutputs(_ rest: [String]) -> [String] {
        let flags = RiskEngine.httpFlags["wget"]!
        var urls: [String] = []
        var logs: [String] = []
        var document: String?
        var dir: String?
        var spider = false
        func take(_ flag: String, _ value: String?) {
            guard let value else { return }
            if flag == "O" || flag == "--output-document" { document = value }
            else if flag == "P" || flag == "--directory-prefix" { dir = value }
            else if flag == "o" || flag == "a" || flag == "--output-file" || flag == "--append-output" { logs.append(value) }
        }
        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            if a == "--" {
                urls += rest[(i + 1)...]
                break
            }
            if a.jsStarts("--") {
                let eq = a.jsIndexOf("=")
                let flag = eq == -1 ? a : a.jsSlice(0, eq)
                if flag == "--spider" { spider = true }
                let takesValue = flags.longValue.contains(flag) || flag == "--directory-prefix"
                if eq != -1 {
                    take(flag, a.jsSlice(eq + 1))
                } else if takesValue {
                    i += 1
                    take(flag, i < rest.count ? rest[i] : nil)
                }
                continue
            }
            if a.jsStarts("-") && a.jsLength > 1 {
                let u = a.u16
                for j in 1..<u.count where flags.shortValue.contains(u[j]) {
                    let glued = j < u.count - 1
                    if glued {
                        take(jsString([u[j]]), jsString(u[(j + 1)...]))
                    } else {
                        i += 1
                        take(jsString([u[j]]), i < rest.count ? rest[i] : nil)
                    }
                    break
                }
                continue
            }
            urls.append(a)
        }
        var files = logs.filter { !isStdout($0) }
        if let document {
            if !isStdout(document) { files.append(document) }
        } else if !spider {
            files += urls.flatMap { remoteNames($0, wget: true) }
        }
        return dir.map { d in files.map { paths.normalize($0).jsStarts("/") ? $0 : d + "/" + $0 } } ?? files
    }

    private static let anyScheme = re(#"^[a-z][a-z0-9+.-]*:\/\/"#, "i")
    private static let queryTailAny = re(#"[?#].*$"#)

    /// The file name `curl -O` or wget gives a URL.
    private func remoteNames(_ url: String, wget: Bool) -> [String] {
        let noScheme = RiskEngine.anyScheme.replaceFirst(url, "")
        let slash = noScheme.jsIndexOf("/")
        let path = slash == -1 ? "" : RiskEngine.queryTailAny.replaceFirst(noScheme.jsSlice(slash), "")
        let names = (wget ? [path] : expandUrlGlobs(path)).map { $0.jsSlice($0.jsLastIndexOf("/") + 1) }
        return names.map { $0.isEmpty && wget ? "index.html" : $0 }.filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private func isReadOnlyName(_ raw: String) -> Bool { RiskEngine.findExecReaders.contains(CommandTokenize.commandBase(raw)) }

    // MARK: destructive commands

    private static let vacuum = re(#"^--vacuum-(time|size|files)(=|$)"#)
    private static let ddDevice = re(#"^of=\/dev\/(sd|nvme|disk|hd|vd)"#)
    private static let diskErase = re(#"^(erase|partition|reformat|zeroDisk|randomDisk)"#, "i")
    private static let deleteFrom = re(#"\bDELETE\s+FROM\b"#, "i")
    private static let whereWord = re(#"\bWHERE\b"#, "i")
    private static let k8sCascade = re(#"^(namespace|ns|persistentvolume|pv|persistentvolumeclaim|pvc|node|no|crd|customresourcedefinition|storageclass|sc)s?$"#)
    private static let sshd = re(#"^sshd?$"#)
    private static let recursiveUpper = re(#"^-[a-zA-Z]*R[a-zA-Z]*$"#)
    private static let adminGroup = re(#"^(sudo|wheel|admin|root)$"#)
    private static let cloudDelete = re(#"terminate-instances|delete-db-instance|delete-cluster|delete-bucket|delete-table"#)

    private func destructiveOn(_ seg: CommandSegment, _ argv: [String]) -> RiskVerdict? {
        let name = CommandTokenize.commandBase(argv[0])
        let sub: String? = argv.count > 1 ? argv[1] : nil
        let second: String? = argv.count > 2 ? argv[2] : nil
        let joined = seg.argv.joined(separator: " ")

        for (prefix, en, vi) in RiskEngine.t3Commands where name == prefix || (prefix == "mkfs" && name.jsStarts("mkfs")) {
            return RiskVerdict(3, L(en, vi))
        }

        if name == "journalctl", let wipe = argv.first(where: { RiskEngine.vacuum.test($0) }) {
            return RiskVerdict(3, L("journalctl \(wipe) deletes old journal entries, that is logs already written.",
                                "journalctl \(wipe) xoá bản ghi journal cũ, tức là làm mất log đã ghi."))
        }
        if name == "dmesg" && argv.dropFirst().contains(where: { ["-C", "-c", "--clear", "--read-clear"].contains($0) }) {
            return RiskVerdict(3, L("dmesg -C wipes the kernel ring buffer.", "dmesg -C xoá sạch ring buffer của kernel."))
        }
        if name == "init" && (sub == "0" || sub == "6") {
            return RiskVerdict(3, L("init 0/6 shuts down or restarts the machine.", "init 0/6 tắt hoặc khởi động lại máy."))
        }

        if name == "rm" {
            if CommandPaths.isRecursiveDelete(argv) {
                for target in operands(argv) {
                    let here = currentDirAlias(target)
                    let alias = here.path.jsEquals(target) ? target : (here.previous ? "$OLDPWD" + here.path.jsSlice(1) : here.path)
                    if paths.isCatastrophicDeleteTarget(target) || paths.isCatastrophicDeleteTarget(alias) {
                        return RiskVerdict(3, L("Recursive delete of \(target), a system path or one that cannot be known yet.",
                                            "Xoá đệ quy vào \(target), đây là đường dẫn hệ thống hoặc chưa xác định được."))
                    }
                }
            }
            if argv.contains(where: { $0.jsIncludes("$(") || $0.jsIncludes("`") }) {
                return RiskVerdict(3, L("The delete target comes from another command, so it cannot be checked first.",
                                    "Đích xoá sinh ra từ lệnh khác nên không kiểm chứng trước được."))
            }
        }

        if name == "find" && findDeletes(argv), let root = sub {
            let absolute = root.jsStarts("/") || root.jsStarts("~") || root.jsStarts("$")
            if absolute && paths.isCatastrophicDeleteTarget(root) {
                return RiskVerdict(3, L("find runs a delete action starting from \(root).", "find chạy hành động xoá bắt đầu từ \(root)."))
            }
        }

        if name == "dd", let of = argv.first(where: { $0.jsStarts("of=") }), RiskEngine.ddDevice.test(of) {
            return RiskVerdict(3, L("dd writes straight to the device \(of.jsSlice(3)).", "dd ghi thẳng vào thiết bị \(of.jsSlice(3))."))
        }

        if name == "diskutil", let sub, RiskEngine.diskErase.test(sub) {
            return RiskVerdict(3, L("diskutil erases or repartitions a disk.", "diskutil xoá hoặc chia lại phân vùng đĩa."))
        }

        if RiskEngine.dbClients.contains(name) {
            for (r, en, vi) in RiskEngine.sqlT3 where r.test(joined) { return RiskVerdict(3, L(en, vi)) }
            if RiskEngine.deleteFrom.test(joined) && !RiskEngine.whereWord.test(joined) {
                return RiskVerdict(3, L("DELETE FROM without WHERE deletes the whole table.", "DELETE FROM không có WHERE sẽ xoá toàn bộ bảng."))
            }
        }

        if name == "docker" || name == "podman" {
            let two = ((sub ?? "") + " " + (second ?? "")).jsTrim
            if sub == "system" && second == "prune" {
                return RiskVerdict(3, L("docker system prune deletes unused resources in bulk, volumes too with a flag.",
                                    "docker system prune xoá hàng loạt tài nguyên không dùng, gồm cả volume nếu có tuỳ chọn."))
            }
            if sub == "volume" && (second == "rm" || second == "prune") {
                return RiskVerdict(3, L("Deleting a volume loses the container's lasting data.", "Xoá volume là mất dữ liệu lưu lâu dài của container."))
            }
            if sub == "container" && second == "prune" {
                return RiskVerdict(3, L("Deletes stopped containers in bulk.", "Xoá hàng loạt container đã dừng."))
            }
            if (sub == "image" || sub == "images") && second == "prune" && argv.contains("-a") {
                return RiskVerdict(3, L("Deletes every unused image, base images too.", "Xoá toàn bộ image không dùng, kể cả image nền."))
            }
            if sub == "network" && second == "prune" { return RiskVerdict(3, L("Deletes networks in bulk.", "Xoá hàng loạt network.")) }
            if (sub == "rm" || sub == "rmi") && argv.contains(where: { $0.jsIncludes("$(") || $0.jsIncludes("`") }) {
                return RiskVerdict(3, L("Deletes containers or images in bulk from the output of another command.",
                                    "Xoá hàng loạt container/image theo kết quả một lệnh khác."))
            }
            if sub == "compose" && argv.contains("down") && (argv.contains("-v") || argv.contains("--volumes")) {
                return RiskVerdict(3, L("docker compose down -v deletes the data volumes too.", "docker compose down -v xoá cả volume dữ liệu."))
            }
            if sub == "swarm" && second == "leave" && argv.contains("--force") {
                return RiskVerdict(3, L("Leaving a swarm with --force loses the cluster state.", "Rời swarm bằng --force làm mất trạng thái cluster."))
            }
            if two == "volume prune" { return RiskVerdict(3, L("Deletes volumes in bulk.", "Xoá hàng loạt volume.")) }
        }

        if name == "kubectl" && sub == "delete" {
            let resource = (second ?? "").jsLower
            if RiskEngine.k8sCascade.test(resource) {
                return RiskVerdict(3, L("Deleting \(resource) takes every resource below it along.", "Xoá \(resource) kéo theo mọi tài nguyên bên dưới."))
            }
            if argv.contains("--all") || argv.contains("--all-namespaces") || argv.contains("-A") {
                return RiskVerdict(3, L("Deletes resources in bulk with --all.", "Xoá hàng loạt tài nguyên bằng --all."))
            }
        }

        if name == "git" {
            if sub == "push" {
                if argv.contains(where: { ["--force", "-f", "--mirror", "--delete", "-d"].contains($0) }) {
                    return RiskVerdict(3, L("git push --force or --delete overwrites history on the remote.",
                                        "git push --force hoặc --delete ghi đè lịch sử trên remote."))
                }
                if argv.contains(where: { $0.jsStarts(":") && $0.jsLength > 1 }) {
                    return RiskVerdict(3, L("git push origin :branch deletes a branch on the remote.", "git push origin :branch xoá nhánh trên remote."))
                }
            }
            if sub == "branch" && argv.contains("-D") {
                return RiskVerdict(3, L("git branch -D deletes a branch even when not merged.", "git branch -D xoá nhánh kể cả khi chưa merge."))
            }
            if sub == "filter-branch" || sub == "filter-repo" {
                return RiskVerdict(3, L("Rewrites the whole history of the repository.", "Viết lại toàn bộ lịch sử repo."))
            }
        }

        if name == "systemctl", let sub {
            if ["poweroff", "reboot", "halt", "kexec", "suspend", "hibernate", "emergency", "rescue"].contains(sub) {
                return RiskVerdict(3, L("systemctl \(sub) shuts down or restarts the machine.", "systemctl \(sub) tắt hoặc khởi động lại máy."))
            }
            if ["stop", "disable", "mask"].contains(sub) {
                let unit = second ?? ""
                if RiskEngine.criticalUnits.test(unit) || unit.jsStarts("systemd-") {
                    return RiskVerdict(3, L("\(sub) of the unit \(unit) may cut the way into the machine.", "\(sub) unit \(unit) có thể làm mất đường truy cập vào máy."))
                }
            }
        }

        if name == "kill" && argv.contains("-9") && (argv.contains("-1") || argv.contains("1")) {
            return RiskVerdict(3, L("kill -9 on PID 1 or every process brings the system down.", "kill -9 vào PID 1 hoặc toàn bộ tiến trình sẽ làm sập hệ thống."))
        }
        if name == "killall" && argv.contains("-9") && argv.contains("-u") {
            return RiskVerdict(3, L("Kills every process of a user.", "Buộc dừng mọi tiến trình của một user."))
        }
        if name == "pkill" {
            if argv.contains("-9") && argv.contains("-f") && argv.contains(".") {
                return RiskVerdict(3, L("pkill -9 -f . matches every process.", "pkill -9 -f . khớp mọi tiến trình."))
            }
            if argv.contains(where: { RiskEngine.sshd.test($0) }) {
                return RiskVerdict(3, L("Killing sshd cuts remote access to the machine.", "Buộc dừng sshd sẽ làm mất đường truy cập máy từ xa."))
            }
        }

        if (name == "chmod" || name == "chown") && argv.contains(where: { RiskEngine.recursiveUpper.test($0) }) {
            for target in operands(argv).dropFirst() where paths.isSystemRootItself(target) {
                return RiskVerdict(3, L("\(name) -R on \(target) breaks the permissions of a whole system tree.",
                                    "\(name) -R lên \(target) phá vỡ quyền của toàn bộ cây thư mục hệ thống."))
            }
        }
        if name == "chmod" && operands(argv).contains("777") && operands(argv).contains(where: { $0 == "/" || $0 == "/*" }) {
            return RiskVerdict(3, L("chmod 777 on the root folder opens everything to every process.", "chmod 777 lên thư mục gốc mở toàn quyền cho mọi tiến trình."))
        }
        if name == "usermod" && argv.contains("-aG") && argv.contains(where: { RiskEngine.adminGroup.test($0) }) {
            return RiskVerdict(3, L("Adding a user to an admin group escalates privileges.", "Thêm user vào nhóm quản trị là leo thang quyền."))
        }

        if name == "iptables" || name == "ip6tables" || name == "nft" {
            if argv.contains(where: { ["-F", "--flush", "-X", "flush"].contains($0) }) {
                return RiskVerdict(3, L("Wipes every firewall rule.", "Xoá sạch rule firewall."))
            }
            if argv.contains("-P") && argv.contains("DROP") {
                return RiskVerdict(3, L("A default DROP policy may lock you out of the machine.", "Đặt policy mặc định DROP có thể tự khoá mình khỏi máy."))
            }
        }
        if name == "ufw" && (sub == "disable" || sub == "reset") {
            return RiskVerdict(3, L("Turns the firewall off or resets it.", "Tắt hoặc reset firewall."))
        }
        if name == "crontab" && argv.contains("-r") {
            return RiskVerdict(3, L("crontab -r deletes the whole schedule without asking.", "crontab -r xoá toàn bộ lịch chạy, không hỏi lại."))
        }
        if (name == "nc" || name == "ncat" || name == "netcat") && argv.contains(where: { $0 == "-e" || $0 == "-c" }) {
            return RiskVerdict(3, L("netcat with -e/-c opens a backdoor that runs commands.", "netcat với -e/-c mở backdoor thực thi lệnh."))
        }
        if name == "terraform" && (sub == "destroy" || (sub == "apply" && argv.contains("-destroy"))) {
            return RiskVerdict(3, L("terraform destroy deletes all the infrastructure it manages.", "terraform destroy xoá toàn bộ hạ tầng đang quản lý."))
        }
        if name == "terraform" && sub == "state" && second == "rm" {
            return RiskVerdict(3, L("Removing resources from the state makes terraform lose track of real infrastructure.",
                                "Gỡ tài nguyên khỏi state khiến terraform mất dấu hạ tầng thật."))
        }
        if name == "pulumi" && sub == "destroy" {
            return RiskVerdict(3, L("pulumi destroy deletes all the infrastructure of the stack.", "pulumi destroy xoá toàn bộ hạ tầng của stack."))
        }
        if name == "aws" {
            if sub == "s3" && second == "rm" && argv.contains("--recursive") {
                return RiskVerdict(3, L("Recursively deletes every object in the bucket.", "Xoá đệ quy toàn bộ object trong bucket."))
            }
            if sub == "s3" && second == "rb" && argv.contains("--force") {
                return RiskVerdict(3, L("Deletes the bucket with all its content.", "Xoá bucket kèm toàn bộ nội dung."))
            }
            if RiskEngine.cloudDelete.test(joined) {
                return RiskVerdict(3, L("Deletes cloud resources beyond recovery.", "Xoá tài nguyên cloud không khôi phục được."))
            }
        }
        if (name == "gcloud" || name == "az") && argv.contains("delete") {
            return RiskVerdict(3, L("Deletes cloud resources beyond recovery.", "Xoá tài nguyên cloud không khôi phục được."))
        }
        return nil
    }

    // MARK: tier 1

    private static let patternFlagGlued = re(#"^--(regexp|file|regex)="#)

    /// The arguments that really are paths read. For search commands the first operand is a pattern.
    private func readOperands(_ name: String, _ argv: [String]) -> [String] {
        if !RiskEngine.patternFirst.contains(name) { return operands(argv) }
        let patternGiven = argv.dropFirst().contains { RiskEngine.patternViaFlag.contains($0) || RiskEngine.patternFlagGlued.test($0) }
        var out: [String] = []
        var skipNext = false
        var patternSeen = patternGiven
        for a in argv.dropFirst() {
            if skipNext { skipNext = false; continue }
            if a.jsStarts("-") && a != "-" {
                if RiskEngine.searchFlagValues.contains(a) { skipNext = true }
                continue
            }
            if !patternSeen {
                patternSeen = true
                if looksLikePath(a) { out.append(a) }
                continue
            }
            out.append(a)
        }
        return out
    }

    private func looksLikePath(_ token: String) -> Bool { token.jsIncludes("/") || token.jsStarts("~") || token.jsStarts("./") }

    private static let journalMutation = re(#"^--(rotate|flush|sync|relinquish-var|update-catalog|setup-keys)(=|$)"#)
    private static let versionFlag = re(#"^(-v|--version|-V)$"#)

    private func checkReadOnly(_ seg: CommandSegment, _ stdinFed: Bool) -> RiskVerdict? {
        let canon = canonicalize(seg.argv)
        if canon.ambiguous { return nil }
        let argv = canon.primary.argv
        let name = CommandTokenize.commandBase(argv[0])
        let sub: String? = argv.count > 1 ? argv[1] : nil

        if RiskEngine.fileReaders.contains(name) {
            for target in readOperands(name, argv) where paths.isSensitiveRead(target) {
                return RiskVerdict(2, L("Sensitive path \(target): reading it needs approval too.", "Đường dẫn nhạy cảm \(target): đọc cũng phải duyệt."))
            }
        }

        switch name {
        case "sed":
            return sedWrites(argv) ? nil : RiskVerdict(1, L("sed writes nothing, it only prints to stdout.", "sed không ghi gì, chỉ in ra stdout."))
        case "awk":
            return awkEscapes(argv) ? nil : RiskVerdict(1, L("awk only filters data to stdout.", "awk chỉ lọc dữ liệu trên stdout."))
        case "find":
            let destructive = argv.contains { ["-delete", "-exec", "-execdir", "-ok", "-okdir", "-fprint", "-fprint0", "-fprintf", "-fls"].contains($0) }
            return destructive ? nil : RiskVerdict(1, L("find only lists, with no writing action.", "find chỉ liệt kê, không có hành động ghi."))
        case "journalctl":
            return argv.contains(where: { RiskEngine.journalMutation.test($0) }) ? nil : RiskVerdict(1, L("journalctl only reads the journal.", "journalctl chỉ đọc journal."))
        case "crontab":
            return argv.contains("-l") ? RiskVerdict(1, L("crontab -l only prints the current schedule.", "crontab -l chỉ in lịch hiện tại.")) : nil
        case "mount":
            return operands(argv).isEmpty ? RiskVerdict(1, L("mount with no arguments only lists.", "mount không đối số chỉ liệt kê.")) : nil
        case "ip", "ifconfig":
            return argv.contains(where: { ["add", "del", "delete", "flush", "set", "change", "replace", "up", "down"].contains($0) })
                ? nil : RiskVerdict(1, L("Only shows the network settings.", "Chỉ xem cấu hình mạng."))
        case "sysctl":
            return argv.contains(where: { $0.jsIncludes("=") || $0 == "-w" }) ? nil : RiskVerdict(1, L("sysctl only reads values.", "sysctl chỉ đọc giá trị."))
        case "curl", "wget", "http", "https":
            return checkHttpReadOnly(name, argv, stdinFed)
        case "node", "python", "python3", "ruby", "perl":
            return argv.count == 2 && RiskEngine.versionFlag.test(sub ?? "") ? RiskVerdict(1, L("Only prints the version.", "Chỉ in phiên bản.")) : nil
        case "nginx":
            return argv.contains("-t") ? RiskVerdict(1, L("nginx -t only checks the configuration.", "nginx -t chỉ kiểm tra cấu hình.")) : nil
        case "apachectl", "httpd":
            return sub == "configtest" ? RiskVerdict(1, L("Only checks the configuration.", "Chỉ kiểm tra cấu hình.")) : nil
        case "git":
            return checkGitReadOnly(argv)
        default:
            break
        }

        if let subTable = RiskEngine.t1Subcommands[name] {
            guard let sub else { return RiskVerdict(1, L("`\(name)` with no arguments only prints help.", "`\(name)` không đối số chỉ in trợ giúp.")) }
            if !subTable.contains(sub) { return nil }
            if let nested = RiskEngine.t1Nested[name]?[sub] {
                guard argv.count > 2 else { return RiskVerdict(1, L("`\(name) \(sub)` only lists.", "`\(name) \(sub)` chỉ liệt kê.")) }
                let second = argv[2]
                if !nested.contains(second) { return nil }
                return RiskVerdict(1, L("`\(name) \(sub) \(second)` only reads the state.", "`\(name) \(sub) \(second)` chỉ đọc trạng thái."))
            }
            return RiskVerdict(1, L("`\(name) \(sub)` only reads the state.", "`\(name) \(sub)` chỉ đọc trạng thái."))
        }

        if RiskEngine.t1Always.contains(name) { return RiskVerdict(1, L("`\(name)` only reads.", "`\(name)` là lệnh chỉ đọc.")) }
        return nil
    }

    private static let gluedO = re(#"^-O(.+)$"#)
    private static let outputDocument = re(#"^--output-document=(.*)$"#)
    private static let helpFlag = re(#"^(-h|--help)$"#)
    private static let helpTopic = re(#"^[a-z0-9-]+$"#, "i")
    private static let versionOrHelp = re(#"^(-V|--version|-h|--help)$"#)

    private func checkHttpReadOnly(_ name: String, _ argv: [String], _ stdinFed: Bool) -> RiskVerdict? {
        let rest = Array(argv.dropFirst())

        // A URL made by another command cannot be checked first: the shape of a channel carrying logs out.
        if rest.contains(where: { $0.jsIncludes("$(") || $0.jsIncludes("`") }) { return nil }

        if let mutation = httpMutation(name, rest, stdinFed) {
            return RiskVerdict(2, L("Request that \(mutation), which changes the state of the target service, so it needs your approval.",
                                "Request \(mutation), tức là đổi trạng thái của dịch vụ đích, nên cần bạn duyệt."))
        }

        let writesFile = rest.indices.contains { i in
            let a = rest[i]
            let next = i + 1 < rest.count ? rest[i + 1] : ""
            if name == "wget" {
                if a == "-O" || a == "--output-document" { return !isStdout(next) }
                if let glued = RiskEngine.gluedO.exec(a) { return !isStdout(glued[1]!) }
                if RiskEngine.outputDocument.test(a) { return !isStdout(a.jsSplit("=").dropFirst().joined(separator: "=")) }
                return false
            }
            if a == "-o" || a == "--output" { return !isStdout(next) }
            if a == "-O" || a == "--remote-name" { return true }
            return false
        }
        if writesFile || (name == "curl" && curlOutputs(rest).writes) { return nil }

        // wget writes a file in the current folder unless told to print to stdout.
        if name == "wget" {
            let toStdout = rest.indices.contains { i in
                let a = rest[i]
                return a == "-O-" || a == "-qO-" || a == "--spider" || a == "--output-document=-"
                    || ((a == "-O" || a == "--output-document") && isStdout(i + 1 < rest.count ? rest[i + 1] : ""))
            }
            if !toStdout { return nil }
        }

        let helpTopic = name == "curl" && rest.count == 2 && RiskEngine.helpFlag.test(rest[0]) && RiskEngine.helpTopic.test(rest[1])
        if rest.isEmpty || (rest.count == 1 && RiskEngine.versionOrHelp.test(rest[0])) || helpTopic {
            return RiskVerdict(1, L("`\(name)` only prints its version or help.", "`\(name)` chỉ in phiên bản hoặc trợ giúp."))
        }

        if let remote = offMachineReason(name, rest) {
            return RiskVerdict(2, L("A request to a host off this machine can carry data out through the URL or headers (\(remote)), so it needs your approval.",
                                "Request tới host ngoài máy có thể mang dữ liệu ra ngoài qua URL hay header (\(remote)), nên cần bạn duyệt."))
        }
        return RiskVerdict(1, L("A read-only HTTP request to loopback, sending no data and writing no file.",
                            "Yêu cầu HTTP chỉ đọc tới loopback, không gửi dữ liệu và không ghi file."))
    }

    private static let v4Loopback = re(#"^127\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$"#)
    private static let v6Loopback = re(#"^(0{1,4}:){7}0{0,3}1$|^::1$|^(0{1,4}:){1,6}:1$"#)

    private func isLoopbackHost(_ host: String) -> Bool {
        if host == "localhost" || host == "localhost." || host == "0.0.0.0" { return true }
        if let v4 = RiskEngine.v4Loopback.exec(host) { return (1...3).allSatisfy { Int(v4[$0]!)! <= 255 } }
        return RiskEngine.v6Loopback.test(host)
    }

    struct HttpFlags {
        /// Short flags that take a value, separate or glued.
        let shortValue: [UInt16]
        /// Long flags that take a separate value.
        let longValue: Set<String>
        /// Long flags whose value is a target URL.
        let urlFlags: Set<String>
        /// Flags that send the request elsewhere than the URL's host, or load the URL from elsewhere.
        let rerouteShort: [UInt16]
        let rerouteLong: Set<String>
    }

    static let httpFlags: [String: HttpFlags] = [
        "curl": HttpFlags(
            shortValue: "AbcCdDEeFHKmoPQrTtuUwxXyYz".u16,
            longValue: [
                "--abstract-unix-socket", "--alt-svc", "--aws-sigv4", "--cacert", "--capath", "--cert", "--cert-type",
                "--ciphers", "--config", "--connect-timeout", "--connect-to", "--continue-at", "--cookie", "--cookie-jar",
                "--create-file-mode", "--crlfile", "--curves", "--data", "--data-ascii", "--data-binary", "--data-raw",
                "--data-urlencode", "--dns-interface", "--dns-ipv4-addr", "--dns-ipv6-addr", "--dns-servers", "--doh-url",
                "--dump-header", "--etag-compare", "--etag-save", "--expect100-timeout", "--form", "--form-string",
                "--header", "--hsts", "--interface", "--json", "--keepalive-time", "--key", "--key-type", "--limit-rate",
                "--local-port", "--max-filesize", "--max-redirs", "--max-time", "--netrc-file", "--noproxy",
                "--oauth2-bearer", "--output", "--output-dir", "--pass", "--pinnedpubkey", "--preproxy", "--proto",
                "--proto-default", "--proto-redir", "--proxy", "--proxy-header", "--proxy-user", "--proxy1.0", "--range",
                "--rate", "--referer", "--request", "--request-target", "--resolve", "--retry", "--retry-delay",
                "--retry-max-time", "--socks4", "--socks4a", "--socks5", "--socks5-hostname", "--speed-limit",
                "--speed-time", "--stderr", "--time-cond", "--trace", "--trace-ascii", "--unix-socket", "--upload-file",
                "--url", "--user", "--user-agent", "--write-out",
                "--delegation", "--ech", "--egd-file", "--engine", "--ftp-account", "--ftp-alternative-to-user",
                "--ftp-method", "--ftp-port", "--ftp-ssl-ccc-mode", "--happy-eyeballs-timeout-ms", "--haproxy-clientip",
                "--hostpubmd5", "--hostpubsha256", "--ip-tos", "--ipfs-gateway", "--keepalive-cnt", "--knownhosts", "--krb",
                "--libcurl", "--login-options", "--mail-auth", "--mail-from", "--mail-rcpt", "--parallel-max",
                "--parallel-max-host", "--proxy-cacert", "--proxy-capath", "--proxy-cert", "--proxy-cert-type",
                "--proxy-ciphers", "--proxy-crlfile", "--proxy-key", "--proxy-key-type", "--proxy-pass",
                "--proxy-pinnedpubkey", "--proxy-service-name", "--proxy-tls13-ciphers", "--proxy-tlsauthtype",
                "--proxy-tlspassword", "--proxy-tlsuser", "--pubkey", "--quote", "--random-file", "--sasl-authzid",
                "--service-name", "--sigalgs", "--socks5-gssapi-service", "--ssl-sessions", "--telnet-option",
                "--tftp-blksize", "--tls-max", "--tls13-ciphers", "--tlsauthtype", "--tlspassword", "--tlsuser",
                "--trace-config", "--upload-flags", "--url-query", "--variable", "--vlan-priority",
            ],
            urlFlags: ["--url"],
            rerouteShort: "xK".u16,
            rerouteLong: ["--proxy", "--proxy1.0", "--preproxy", "--socks4", "--socks4a", "--socks5", "--socks5-hostname",
                          "--resolve", "--connect-to", "--doh-url", "--dns-servers", "--config"]),
        "wget": HttpFlags(
            shortValue: "oaiBetOTwQPlARDXIU".u16,
            longValue: [
                "--output-file", "--append-output", "--input-file", "--base", "--execute", "--tries", "--output-document",
                "--timeout", "--dns-timeout", "--connect-timeout", "--read-timeout", "--wait", "--waitretry", "--quota",
                "--directory-prefix", "--level", "--accept", "--reject", "--domains", "--exclude-domains",
                "--include-directories", "--exclude-directories", "--user-agent", "--header", "--user", "--password",
                "--http-user", "--http-password", "--proxy-user", "--proxy-password", "--referer", "--load-cookies",
                "--save-cookies", "--post-data", "--post-file", "--method", "--body-data", "--body-file", "--bind-address",
                "--limit-rate", "--max-redirect", "--ca-certificate", "--certificate", "--private-key", "--config",
                "--progress",
            ],
            urlFlags: [],
            rerouteShort: "eiB".u16,
            rerouteLong: ["--execute", "--input-file", "--base", "--config"]),
        "http": HttpFlags(
            shortValue: "aAospP".u16,
            longValue: [
                "--auth", "--auth-type", "--output", "--session", "--session-read-only", "--proxy", "--verify", "--cert",
                "--cert-key", "--ssl", "--ciphers", "--timeout", "--max-redirects", "--style", "--print", "--history-print",
                "--pretty", "--format-options", "--boundary", "--raw", "--default-scheme",
                "--response-charset", "--response-mime", "--cert-key-pass",
            ],
            urlFlags: [],
            rerouteShort: [],
            rerouteLong: ["--proxy"]),
    ]

    private static let httpBodyFlags: [String: [String]] = [
        "curl": ["--data", "--data-ascii", "--data-binary", "--data-raw", "--data-urlencode", "--json", "--form", "--form-string", "--upload-file"],
        "wget": ["--post-data", "--post-file", "--body-data", "--body-file", "--method"],
        "http": ["--raw"],
    ]

    private static let wgetrcBody = re(#"^\s*(method|postdata|postfile|bodydata|bodyfile)\s*="#)
    private static let readMethod = re(#"^(GET|HEAD)$"#, "i")
    private static let httpieWrite = re(#"^(POST|PUT|PATCH|DELETE|OPTIONS)$"#, "i")
    private static let gluedX = re(#"^-X(.+)$"#)
    private static let requestEq = re(#"^--request=(.*)$"#)
    private static let dataFlag = re(#"^--(expand-)?data"#)
    private static let httpieModeFlag = re(#"^--(json|form)$"#)
    private static let bodyEq = re(#"^--(post-file|post-data|body-file|body-data|method)(=|$)"#)
    private static let httpieFileItem = re(#"^[\w.-]+=@"#)
    private static let expandPrefix = re(#"^--expand-"#)

    private func isReadMethod(_ m: String?) -> Bool { m.map { RiskEngine.readMethod.test($0) } ?? false }

    private func wgetrcSendsBody(_ value: String?) -> Bool {
        RiskEngine.wgetrcBody.test((value ?? "").jsLower.jsRemoving([cu("_"), cu("-")]))
    }

    /// How an HTTP command sends a body or uses a method other than GET and HEAD, or nil when it only reads.
    private func httpMutation(_ name: String, _ rest: [String], _ stdinFed: Bool, bodyOnly: Bool = false) -> String? {
        let tool = name == "https" ? "http" : name
        let asQuery = bodyOnly && tool == "curl" && curlGet(rest)
        func isData(_ flag: String) -> Bool { asQuery && (flag == "-d" || RiskEngine.dataFlag.test(flag)) }
        let bodyFlags = (RiskEngine.httpBodyFlags[tool] ?? []).filter { !isData($0) }
        let shortValue = RiskEngine.httpFlags[tool]?.shortValue ?? []

        func method(_ m: String) -> String { L("uses the method \(m)", "dùng method \(m)") }
        func body(_ f: String) -> String { L("sends a body through the flag \(f)", "gửi body qua tuỳ chọn \(f)") }
        let unknown = L("(unknown)", "(không rõ)")

        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            let next: String? = i + 1 < rest.count ? rest[i + 1] : nil

            if tool == "http" && RiskEngine.httpieWrite.test(a) { return method(a) }
            if a == "-X" || a == "--request" {
                let m = next ?? ""
                if !m.isEmpty && !isReadMethod(m) { return method(m) }
            }
            if let legacy = RiskEngine.gluedX.exec(a) ?? RiskEngine.requestEq.exec(a), !isReadMethod(legacy[1]) {
                return method(legacy[1] ?? "")
            }
            let httpieMode = bodyOnly && tool == "http" && RiskEngine.httpieModeFlag.test(a)
            let head = a.jsSplit("=")[0]
            if (a == "-d" || a.jsStarts("--data") || a == "-F" || a == "--form" || a == "-T" || a == "--upload-file" || a == "--json"
                || RiskEngine.bodyEq.test(a)) && !isData(head) && !httpieMode {
                return body(head)
            }
            if RiskEngine.httpieFileItem.test(a) { return L("sends a body through the item \(a)", "gửi body qua mục \(a)") }

            if a.jsStarts("--") && a.jsLength > 2 {
                let eq = a.jsIndexOf("=")
                let flag = eq == -1 ? a : a.jsSlice(0, eq)
                let base = tool == "curl" ? RiskEngine.expandPrefix.replaceFirst(flag, "--") : flag
                let value: String? = eq == -1 ? next : a.jsSlice(eq + 1)
                if base.jsLength > 2 && !isData(flag) && bodyFlags.contains(where: { $0.jsStarts(base) }) { return body(flag) }
                if tool == "curl" && base.jsLength > 2 && "--request".jsStarts(base) && (base != "--request" || !isReadMethod(value)) {
                    return method(value ?? unknown)
                }
                if tool == "wget" && base.jsLength > 2 && "--execute".jsStarts(base) && wgetrcSendsBody(value) {
                    return L("sends a body through the wgetrc command \(value ?? "")", "gửi body qua lệnh wgetrc \(value ?? "")")
                }
                continue
            }

            if a.jsStarts("-") && a.jsLength > 1 && !a.jsStarts("--") {
                let u = a.u16
                for j in 1..<u.count {
                    let c = u[j]
                    let value: String? = j == u.count - 1 ? next : jsString(u[(j + 1)...])
                    if tool == "curl" && "dFT".u16.contains(c) && !(a == "-d" && isData(a)) { return body("-" + jsString([c])) }
                    if tool == "curl" && c == cu("X") {
                        if !isReadMethod(value) { return method(value ?? unknown) }
                        break
                    }
                    if tool == "wget" && c == cu("e") {
                        if wgetrcSendsBody(value) {
                            return L("sends a body through the wgetrc command \(value ?? "")", "gửi body qua lệnh wgetrc \(value ?? "")")
                        }
                        break
                    }
                    if shortValue.contains(c) { break }
                }
            }
        }

        if tool != "http" { return nil }

        let positionals = httpiePositionals(rest)
        let m: String? = positionals.count >= 2 && RiskEngine.letters.test(positionals[0]) ? positionals[0] : nil
        if let m, !isReadMethod(m) { return method(m) }
        if let item = positionals.dropFirst(m == nil ? 1 : 2).first(where: httpieSendsBody) {
            return L("sends a body through the item \(item)", "gửi body qua mục \(item)")
        }
        if stdinFed && !rest.contains("-I") && !rest.contains("--ignore-stdin") { return L("sends stdin as the body", "gửi stdin làm body") }
        return nil
    }

    private func curlGet(_ rest: [String]) -> Bool {
        let shortValue = RiskEngine.httpFlags["curl"]!.shortValue
        for a in rest {
            if a == "--" { return false }
            if a == "--get" { return true }
            if !a.jsStarts("-") || a.jsStarts("--") { continue }
            let u = a.u16
            for j in 1..<max(u.count, 1) {
                if u[j] == cu("G") { return true }
                if shortValue.contains(u[j]) { break }
            }
        }
        return false
    }

    private func httpiePositionals(_ rest: [String]) -> [String] {
        let flags = RiskEngine.httpFlags["http"]!
        var out: [String] = []
        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            if a == "--" {
                out += rest[(i + 1)...]
                break
            }
            if a.jsStarts("--") {
                if !a.jsIncludes("=") && flags.longValue.contains(a) { i += 1 }
                continue
            }
            if a.jsStarts("-") && a.jsLength > 1 {
                let u = a.u16
                for j in 1..<u.count where flags.shortValue.contains(u[j]) {
                    if j == u.count - 1 { i += 1 }
                    break
                }
                continue
            }
            out.append(a)
        }
        return out
    }

    private static let itemSeparator = re(#"[:=@;]"#)

    private func httpieSendsBody(_ item: String) -> Bool {
        if item.jsIncludes("\\") { return true }
        let at = RiskEngine.itemSeparator.search(item)
        if at == -1 { return true }
        let sep = item.jsSlice(at)
        if sep.jsStarts(":=") { return true }
        if sep.jsStarts("==") || sep.jsStarts(":") { return false }
        return sep != ";"
    }


    /// Why the request of an HTTP command may leave this machine, or nil when every URL is loopback.
    private func offMachineReason(_ name: String, _ rest: [String]) -> String? {
        let flags = RiskEngine.httpFlags[name == "https" ? "http" : name]!
        var positionals: [String] = []
        var urls: [String] = []
        var i = 0
        while i < rest.count {
            let a = rest[i]
            defer { i += 1 }
            if a == "--" {
                positionals += rest[(i + 1)...]
                break
            }
            if a.jsStarts("--") {
                let eq = a.jsIndexOf("=")
                let flag = eq == -1 ? a : a.jsSlice(0, eq)
                if flags.rerouteLong.contains(flag) {
                    return L("the flag \(flag) changes the real target or loads the URL from elsewhere", "tuỳ chọn \(flag) đổi đích thật hoặc nạp URL từ chỗ khác")
                }
                let glued: String? = eq == -1 ? nil : a.jsSlice(eq + 1)
                if flags.urlFlags.contains(flag) {
                    if let glued {
                        urls.append(glued)
                    } else {
                        i += 1
                        urls.append(i < rest.count ? rest[i] : "")
                    }
                } else if glued == nil && flags.longValue.contains(flag) {
                    i += 1
                }
                continue
            }
            if a.jsStarts("-") && a.jsLength > 1 {
                let u = a.u16
                for j in 1..<u.count {
                    let c = u[j]
                    if flags.rerouteShort.contains(c) {
                        let f = "-" + jsString([c])
                        return L("the flag \(f) changes the real target or loads the URL from elsewhere", "tuỳ chọn \(f) đổi đích thật hoặc nạp URL từ chỗ khác")
                    }
                    if flags.shortValue.contains(c) {
                        if j == u.count - 1 { i += 1 }
                        break
                    }
                }
                continue
            }
            positionals.append(a)
        }

        if name == "http" || name == "https" {
            let start = RiskEngine.readMethod.test(positionals.first ?? "") ? 1 : 0
            if start < positionals.count { urls.append(positionals[start]) }
        } else {
            urls += positionals
        }

        if urls.isEmpty { return L("no URL can be told apart from the arguments", "không tách được URL khỏi đối số") }
        for url in urls {
            guard let host = urlHost(url, httpie: name == "http" || name == "https") else {
                return L("no host can be read from \(url)", "không tách được host khỏi \(url)")
            }
            if !isLoopbackHost(host) { return L("host \(host)", "host \(host)") }
        }
        return nil
    }

    private static let schemeName = re(#"^([a-z][a-z0-9+.-]*):\/\/"#, "i")
    private static let httpScheme = re(#"^https?$"#, "i")
    private static let bareScheme = re(#"^[a-z][a-z0-9+.-]*:(?!\d|\$)"#, "i")
    private static let authorityEnd = re(#"[/?#]"#)

    /// The lower-cased host of an http or https URL, with or without scheme, or nil.
    private func urlHost(_ url: String, httpie: Bool) -> String? {
        var rest = url
        let scheme = RiskEngine.schemeName.exec(rest)
        if let scheme {
            if !RiskEngine.httpScheme.test(scheme[1]!) { return nil }
            rest = rest.jsSlice(scheme.length)
        } else if RiskEngine.bareScheme.test(rest) {
            return nil
        }
        let end = RiskEngine.authorityEnd.search(rest)
        let authority = end == -1 ? rest : rest.jsSlice(0, end)
        if authority.jsIncludes("\\") { return nil }
        let hostPort = authority.jsSlice(authority.jsLastIndexOf("@") + 1)
        let host: String
        if hostPort.jsStarts("[") {
            let close = hostPort.jsIndexOf("]")
            if close == -1 { return nil }
            host = hostPort.jsSlice(1, close)
        } else {
            let colon = hostPort.jsIndexOf(":")
            host = colon == -1 ? hostPort : hostPort.jsSlice(0, colon)
        }
        if host.isEmpty { return httpie && scheme == nil && hostPort.jsStarts(":") ? "localhost" : nil }
        return host.jsLower
    }

    private func checkGitReadOnly(_ argv: [String]) -> RiskVerdict? {
        guard argv.count > 1 else { return RiskVerdict(1, L("`git` with no arguments only prints help.", "`git` không đối số chỉ in trợ giúp.")) }
        let sub = argv[1]
        if !RiskEngine.t1Subcommands["git"]!.contains(sub) { return nil }
        let flags = Array(argv.dropFirst(2))
        switch sub {
        case "branch":
            return flags.contains(where: { ["-d", "-D", "-m", "-M", "-c", "-C", "--delete", "--move", "--set-upstream-to", "-u"].contains($0) })
                ? nil : RiskVerdict(1, L("`git branch` only lists branches.", "`git branch` chỉ liệt kê nhánh."))
        case "tag":
            return flags.contains(where: { ["-d", "--delete", "-a", "-s", "-f", "-m"].contains($0) })
                ? nil : RiskVerdict(1, L("`git tag` only lists tags.", "`git tag` chỉ liệt kê tag."))
        case "stash":
            return flags.first == "list" || flags.first == "show" ? RiskVerdict(1, L("`git stash list` only reads.", "`git stash list` chỉ đọc.")) : nil
        case "remote":
            let listing = flags.isEmpty || flags.allSatisfy { ["-v", "--verbose", "show", "get-url"].contains($0) || !$0.jsStarts("-") }
            if !listing { return nil }
            return flags.contains(where: { ["add", "remove", "rm", "rename", "set-url", "prune"].contains($0) })
                ? nil : RiskVerdict(1, L("`git remote` only lists remotes.", "`git remote` chỉ liệt kê remote."))
        case "config":
            return flags.contains(where: { ["--get", "--get-all", "--get-regexp", "--list", "-l"].contains($0) })
                ? RiskVerdict(1, L("`git config` only reads values.", "`git config` chỉ đọc giá trị.")) : nil
        case "worktree":
            return flags.first == "list" ? RiskVerdict(1, L("`git worktree list` only lists.", "`git worktree list` chỉ liệt kê.")) : nil
        case "bisect":
            return flags.first == "log" || flags.first == "view" ? RiskVerdict(1, L("`git bisect log` only reads.", "`git bisect log` chỉ đọc.")) : nil
        case "fetch":
            return flags.contains(where: { ["--prune", "-p", "--force", "-f"].contains($0) })
                ? RiskVerdict(2, L("`git fetch --prune` deletes local tracking refs.", "`git fetch --prune` xoá ref theo dõi ở local."))
                : RiskVerdict(1, L("`git fetch` only downloads, it does not change the working tree.", "`git fetch` chỉ tải về, không đổi cây làm việc."))
        default:
            return RiskVerdict(1, L("`git \(sub)` only reads the repository state.", "`git \(sub)` chỉ đọc trạng thái repo."))
        }
    }
}
