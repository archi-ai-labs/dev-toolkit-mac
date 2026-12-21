import Foundation

// Path rules for the command risk classifier (CommandRisk.swift), ported from agentic-ai src/safety/paths.ts.
//
// Three groups: sensitive paths (reading needs approval), forbidden writes (tier 3) and catastrophic delete
// targets (tier 3). The self-protection rules of agentic-ai guard its own install folder; here they guard a
// list of protected roots instead (Dev Buddy's app, NOW's data and Dev Buddy's support folder by default).
// Each root keeps the agentic-ai logic as is: its siblings named `<name>-e<k>` and `<name>-prod` count as
// the same install, and its parent folder and everything above it count as containers of installs.

/// Node's `path.posix` functions, on UTF-16 code units like Node.
enum PosixPath {
    private static let slash = cu("/"), dot = cu(".")

    private static func normalizeString(_ path: [UInt16], _ allowAboveRoot: Bool) -> [UInt16] {
        var res: [UInt16] = []
        var lastSegmentLength = 0
        var lastSlash = -1
        var dots = 0
        var code: UInt16 = 0
        var i = 0
        while i <= path.count {
            if i < path.count {
                code = path[i]
            } else if code == slash {
                break
            } else {
                code = slash
            }

            if code == slash {
                if lastSlash == i - 1 || dots == 1 {
                    // nothing
                } else if dots == 2 {
                    if res.count < 2 || lastSegmentLength != 2 || res[res.count - 1] != dot || res[res.count - 2] != dot {
                        if res.count > 2 {
                            if let lastSlashIndex = res.lastIndex(of: slash) {
                                res = Array(res[..<lastSlashIndex])
                                lastSegmentLength = res.count - 1 - (res.lastIndex(of: slash) ?? -1)
                            } else {
                                res = []
                                lastSegmentLength = 0
                            }
                            lastSlash = i
                            dots = 0
                            i += 1
                            continue
                        } else if !res.isEmpty {
                            res = []
                            lastSegmentLength = 0
                            lastSlash = i
                            dots = 0
                            i += 1
                            continue
                        }
                    }
                    if allowAboveRoot {
                        res += res.isEmpty ? [dot, dot] : [slash, dot, dot]
                        lastSegmentLength = 2
                    }
                } else {
                    if !res.isEmpty {
                        res.append(slash)
                    }
                    res += path[(lastSlash + 1)..<i]
                    lastSegmentLength = i - lastSlash - 1
                }
                lastSlash = i
                dots = 0
            } else if code == dot && dots != -1 {
                dots += 1
            } else {
                dots = -1
            }
            i += 1
        }
        return res
    }

    static func normalize(_ text: String) -> String {
        let path = text.u16
        if path.isEmpty { return "." }
        let isAbsolute = path[0] == slash
        let trailing = path[path.count - 1] == slash
        var p = normalizeString(path, !isAbsolute)
        if p.isEmpty {
            if isAbsolute { return "/" }
            return trailing ? "./" : "."
        }
        if trailing { p.append(slash) }
        return (isAbsolute ? "/" : "") + jsString(p)
    }

    static func resolve(_ args: [String], cwd: String) -> String {
        if args.isEmpty || (args.count == 1 && (args[0].isEmpty || args[0] == ".")) {
            if cwd.jsStarts("/") { return cwd }
        }
        var resolved: [UInt16] = []
        var absolute = false
        for path in args.reversed() where !absolute {
            let u = path.u16
            if u.isEmpty { continue }
            resolved = u + [slash] + resolved
            absolute = u[0] == slash
        }
        if !absolute {
            resolved = cwd.u16 + [slash] + resolved
            absolute = cwd.jsStarts("/")
        }
        let p = normalizeString(resolved, !absolute)
        if absolute { return "/" + jsString(p) }
        return p.isEmpty ? "." : jsString(p)
    }

    static func basename(_ text: String) -> String {
        let path = text.u16
        var start = 0, end = -1, matchedSlash = true
        var i = path.count - 1
        while i >= 0 {
            if path[i] == slash {
                if !matchedSlash { start = i + 1; break }
            } else if end == -1 {
                matchedSlash = false
                end = i + 1
            }
            i -= 1
        }
        if end == -1 { return "" }
        return jsString(path[start..<end])
    }

    static func dirname(_ text: String) -> String {
        let path = text.u16
        if path.isEmpty { return "." }
        let hasRoot = path[0] == slash
        var end = -1, matchedSlash = true
        var i = path.count - 1
        while i >= 1 {
            if path[i] == slash {
                if !matchedSlash { end = i; break }
            } else {
                matchedSlash = false
            }
            i -= 1
        }
        if end == -1 { return hasRoot ? "/" : "." }
        if hasRoot && end == 1 { return "//" }
        return jsString(path[..<end])
    }
}

/// One protected root and its siblings.
struct InstallFamily {
    /// The root as given, normalized.
    let root: String
    /// Segments of the shared parent folder, lower-cased.
    let parent: [String]
    /// Folder name of the root without `-e<k>` or `-prod`, lower-cased.
    let base: String
    /// Sample names to try a glob against.
    let samples: [String]

    /// `^<base>(-(e\d+|prod))?$` on a lower-cased name.
    func isMember(_ name: String) -> Bool {
        if name.jsEquals(base) { return true }
        guard name.jsStarts(base + "-") else { return false }
        let tail = name.jsSlice(base.jsLength + 1).u16
        if jsString(tail) == "prod" { return true }
        return tail.count >= 2 && tail[0] == cu("e") && tail.dropFirst().allSatisfy(jsIsDigit)
    }
}

final class CommandPaths {
    let home: String
    let roots: [String]
    private(set) var families: [InstallFamily] = []

    /// The process folder, which Node's `path.resolve` reads for a relative path. Read once per classification.
    private let processCwd: String
    /// `normalize` results by exact input: the folder rules normalize the same folders again for every piece.
    private var normalized: [[UInt16]: String] = [:]

    init(home: String, roots: [String]) {
        self.home = home
        let cwd = FileManager.default.currentDirectoryPath
        processCwd = cwd
        var list: [String] = []
        for raw in roots {
            var r = raw
            if r == "~" || r.jsStarts("~/") { r = home + r.jsSlice(1) }
            r = PosixPath.resolve([r], cwd: cwd)
            if !list.contains(where: { $0.jsEquals(r) }) { list.append(r) }
        }
        self.roots = list
        families = list.map(installFamily)
    }

    private static let homeWord = JSRegex.lit(#"^\$HOME\b"#)
    private static let trailingSlashes = JSRegex.lit(#"\/+$"#)

    /// Expands `~`, `$HOME`, merges `//` and resolves `..` before any match.
    func normalize(_ input: String) -> String {
        let key = input.u16
        if let known = normalized[key] { return known }
        var p = input.jsTrim
        if p.jsStarts("~/") || p == "~" { p = home + p.jsSlice(1) }
        if p.jsStarts("$HOME") { p = CommandPaths.homeWord.replaceFirst(p, home) }
        if p.jsStarts("${HOME}") { p = home + p.jsSlice(7) }
        p = PosixPath.normalize(p)
        if p.jsLength > 1 && p.jsEnds("/") { p = CommandPaths.trailingSlashes.replaceFirst(p, "") }
        normalized[key] = p
        return p
    }

    /// Resolves `raw` from folder `dir`, as the shell resolves a relative target.
    func resolveFrom(_ dir: String, _ raw: String) -> String {
        PosixPath.resolve([processCwd, normalize(dir), normalize(raw)], cwd: processCwd)
    }

    // MARK: installs

    private static let privateAlias = JSRegex.lit(#"^\/private(?=\/(tmp|var|etc)(\/|$))"#, "i")

    /// macOS makes `/tmp`, `/var` and `/etc` links into `/private`, so both spellings become one.
    func unaliasPrivate(_ p: String) -> String { CommandPaths.privateAlias.replaceFirst(p, "") }

    private static let installSuffix = JSRegex.lit(#"-(e\d+|prod)$"#)

    private func installFamily(_ selfRoot: String) -> InstallFamily {
        let root = unaliasPrivate(normalize(selfRoot)).jsLower
        let base = CommandPaths.installSuffix.replaceFirst(PosixPath.basename(root), "")
        return InstallFamily(root: selfRoot, parent: PosixPath.dirname(root).jsSplit("/").filter { !$0.isEmpty },
                             base: base, samples: [base, base + "-e1", base + "-prod"])
    }

    private static func hasGlob(_ s: String) -> Bool {
        s.utf16.contains { $0 == cu("*") || $0 == cu("?") || $0 == cu("[") || $0 == cu("{") }
    }

    /// Whether a path segment holding a glob may match `name`. Braces or a broken glob count as a match.
    func globMatches(_ glob: String, _ name: String) -> Bool {
        if glob.jsIncludes("{") { return true }
        let g = glob.u16
        var re = ""
        var i = 0
        while i < g.count {
            let c = g[i]
            if c == cu("*") {
                re += ".*"
            } else if c == cu("?") {
                re += "."
            } else if c == cu("["), glob.jsIndexOf("]", i + 2) != -1 {
                let end = glob.jsIndexOf("]", i + 2)
                var body = glob.jsSlice(i + 1, end)
                if body.jsStarts("!") { body = "^" + body.jsSlice(1) }
                re += "[" + body.jsReplacingAll("\\", "\\\\") + "]"
                i = end
            } else {
                re += (".*+?^${}()|[]\\".u16.contains(c) ? "\\" : "") + jsString([c])
            }
            i += 1
        }
        guard let rx = try? JSRegex("^" + re + "$", "i") else { return true }
        return rx.test(name)
    }

    func segmentMatches(_ segment: String, _ want: String) -> Bool {
        CommandPaths.hasGlob(segment) ? globMatches(segment, want) : segment.jsLower == want
    }

    func isInstallName(_ segment: String, _ family: InstallFamily) -> Bool {
        CommandPaths.hasGlob(segment) ? family.samples.contains { globMatches(segment, $0) } : family.isMember(segment.jsLower)
    }

    struct InstallPath {
        let root: String
        let inside: String
    }

    /// The install of `family` holding the absolute path `rawPath`, or nil. Case-insensitive like APFS.
    func installOf(_ rawPath: String, _ family: InstallFamily) -> InstallPath? {
        let p = unaliasPrivate(normalize(rawPath))
        if !p.jsStarts("/") { return nil }
        let segments = p.jsSplit("/").filter { !$0.isEmpty }
        let n = family.parent.count
        if segments.count <= n { return nil }
        for (i, want) in family.parent.enumerated() where !segmentMatches(segments[i], want) { return nil }
        if !isInstallName(segments[n], family) { return nil }
        return InstallPath(root: "/" + segments[0...n].joined(separator: "/"), inside: segments[(n + 1)...].joined(separator: "/"))
    }

    /// The install holding `rawPath` among every protected root, the first one found.
    func installOf(_ rawPath: String) -> InstallPath? {
        for f in families { if let hit = installOf(rawPath, f) { return hit } }
        return nil
    }

    func installRootOf(_ rawPath: String) -> String? { installOf(rawPath)?.root }

    private static let installKeep = [
        JSRegex.lit(#"^data(\/|$)"#, "i"),
        JSRegex.lit(#"\.db(-wal|-shm|-journal)?$"#, "i"),
        JSRegex.lit(#"^\.env(\.(?!example(\/|$))[^/]*)?(\/|$)"#, "i"),
    ]

    static let keptNames = ["data", ".env", ".env.*", "*.db", "*.db-wal", "*.db-shm", "*.db-journal"]
    private static let notKept = ".env.example"
    private static let globMeta = JSRegex.lit(#"[*?[\\]"#)
    private static let extensionPart = JSRegex.lit(#"\.([^.*?[\\]+)"#)

    /// A glob whose letters already rule out everything worth keeping (`core.*`, `*.log.*`).
    func globSkipsKept(_ glob: String) -> Bool {
        let g = glob.jsLower
        if g.jsIncludes("{") { return false }
        let meta = CommandPaths.globMeta.search(g)
        let prefix = meta == -1 ? g : g.jsSlice(0, meta)
        let keptPrefix = "data".jsStarts(prefix) || prefix.jsStarts("data") || ".env.".jsStarts(prefix) || prefix.jsStarts(".env.")
        if !keptPrefix { return true }
        if g.jsStarts(".") { return false }
        return CommandPaths.extensionPart.matchAll(g).contains { m in
            let ext = m[1]!
            return m.index > 0 && !"db".jsStarts(ext) && !ext.jsStarts("db")
        }
    }

    func isKeptInside(_ inside: String) -> Bool {
        if inside.isEmpty { return true }
        let first = inside.jsSplit("/")[0]
        if CommandPaths.hasGlob(first) && !globSkipsKept(first) && globMayMatchAny(first, CommandPaths.keptNames, shell: true) { return true }
        return CommandPaths.installKeep.contains { $0.test(inside) }
    }

    private enum GlobToken {
        case star
        case one((UInt16) -> Bool)
        var isStar: Bool { if case .star = self { return true } else { return false } }
        func test(_ c: UInt16) -> Bool { if case .one(let f) = self { return f(c) } else { return true } }
    }

    private static let alphabet: [UInt16] = (32..<127).map { UInt16($0) }

    private static func lowerUnits(_ s: String) -> [UInt16] { s.jsLower.u16 }

    private func globTokens(_ glob: String) -> [GlobToken] {
        var out: [GlobToken] = []
        let g = glob.u16
        func lit(_ c: UInt16) -> GlobToken {
            let want = CommandPaths.lowerUnits(jsString([c]))
            return .one { CommandPaths.lowerUnits(jsString([$0])) == want }
        }
        var i = 0
        while i < g.count {
            let c = g[i]
            if c == cu("*") {
                if !(out.last?.isStar ?? false) { out.append(.star) }
            } else if c == cu("?") {
                out.append(.one { _ in true })
            } else if c == cu("["), glob.jsIndexOf("]", i + 2) != -1 {
                let end = glob.jsIndexOf("]", i + 2)
                var body = Array(g[(i + 1)..<end])
                let negated = body.first == cu("!") || body.first == cu("^")
                if negated { body.removeFirst() }
                let set = CommandPaths.lowerUnits(jsString(body))
                let inSet: (UInt16) -> Bool = { x in
                    let lv = CommandPaths.lowerUnits(jsString([x]))
                    // JavaScript compares one-unit strings; a lower-cased letter that grows is compared as a string.
                    var k = 0
                    while k < set.count {
                        if k + 1 < set.count && set[k + 1] == cu("-") && k + 2 < set.count {
                            if lv.lexicographicallyPrecedes([set[k]]) == false && ([set[k + 2]].lexicographicallyPrecedes(lv) == false) { return true }
                            k += 3
                            continue
                        } else if lv == [set[k]] {
                            return true
                        }
                        k += 1
                    }
                    return false
                }
                out.append(.one { inSet($0) != negated })
                i = end
            } else if c == cu("\\") && i + 1 < g.count {
                i += 1
                out.append(lit(g[i]))
            } else {
                out.append(lit(c))
            }
            i += 1
        }
        return out
    }

    /// Whether some name matches both globs.
    func globsIntersect(_ a: String, _ b: String) -> Bool {
        let A = globTokens(a), B = globTokens(b)
        var memo: [Int: Bool] = [:]
        func go(_ i: Int, _ j: Int) -> Bool {
            let key = i * (B.count + 1) + j
            if let seen = memo[key] { return seen }
            let x: GlobToken? = i < A.count ? A[i] : nil
            let y: GlobToken? = j < B.count ? B[j] : nil
            var ok = x == nil && y == nil
            if !ok, let x, x.isStar { ok = go(i + 1, j) }
            if !ok, let y, y.isStar { ok = go(i, j + 1) }
            if !ok, let x, let y, !(x.isStar && y.isStar) {
                ok = CommandPaths.alphabet.contains { c in (x.isStar || x.test(c)) && (y.isStar || y.test(c)) }
                    && go(x.isStar ? i : i + 1, y.isStar ? j : j + 1)
            }
            memo[key] = ok
            return ok
        }
        return go(0, 0)
    }

    /// Whether a glob for one name may match one of `names`. `shell`: a glob expanded by the shell, where a
    /// leading wildcard skips dot names and braces cannot be read.
    func globMayMatchAny(_ glob: String, _ names: [String], shell: Bool) -> Bool {
        if shell && glob.jsIncludes("{") { return true }
        return names.contains { name in
            if shell && name.jsStarts(".") && !glob.jsStarts(".") { return false }
            return globsIntersect(glob, name)
        }
    }

    /// Whether deleting or moving `rawPath` loses a protected root, its `data/`, `.db` or `.env`, or a folder
    /// that contains protected roots.
    func isInstallDeleteTarget(_ rawPath: String) -> Bool {
        families.contains { isInstallDeleteTarget(rawPath, $0) }
    }

    private func isInstallDeleteTarget(_ rawPath: String, _ family: InstallFamily) -> Bool {
        let p = unaliasPrivate(normalize(rawPath))
        if !p.jsStarts("/") { return false }
        let segments = p.jsSplit("/").filter { !$0.isEmpty }
        if segments.count <= family.parent.count {
            return segments.enumerated().allSatisfy { segmentMatches($0.element, family.parent[$0.offset]) }
        }
        guard let hit = installOf(p, family) else { return false }
        return isKeptInside(hit.inside)
    }

    private static let leadingDots = JSRegex.lit(#"^(\.\.?(\/|$))+"#)

    /// Whether a relative delete target may hit something worth keeping, when the folder is unknown.
    func mayBeInstallDeleteTarget(_ rawTarget: String) -> Bool {
        let rest = CommandPaths.leadingDots.replaceFirst(normalize(rawTarget), "")
        if isKeptInside(rest) { return true }
        let first = rest.jsSplit("/")[0]
        return families.contains { isInstallName(first, $0) }
    }

    /// A folder that contains protected roots: their shared parent or a folder above it.
    func isInstallContainer(_ rawPath: String) -> Bool {
        let p = unaliasPrivate(normalize(rawPath))
        if !p.jsStarts("/") { return false }
        let segments = p.jsSplit("/").filter { !$0.isEmpty }
        return families.contains { family in
            segments.count <= family.parent.count && segments.enumerated().allSatisfy { segmentMatches($0.element, family.parent[$0.offset]) }
        }
    }

    private static let nameTest = JSRegex.lit(#"^-i?name$"#)
    private static let envFamilyStart = JSRegex.lit(#"^[.?[]"#)
    private static let envWord = JSRegex.lit(#"env"#, "i")

    /// Whether the pattern of a `find` name test may select something worth keeping when scanning from
    /// `root`, a folder that contains protected roots.
    func findTestMayBeKept(_ test: String, _ pattern: String, _ root: String) -> Bool {
        families.contains { findTestMayBeKept(test, pattern, root, $0) }
    }

    private func findTestMayBeKept(_ test: String, _ pattern: String, _ root: String, _ family: InstallFamily) -> Bool {
        let depth = unaliasPrivate(normalize(root)).jsSplit("/").filter { !$0.isEmpty }.count
        var base = ""
        for c in family.samples[0].u16 {
            if c == cu("*") || c == cu("?") || c == cu("[") || c == cu("\\") { base += "\\" }
            base += jsString([c])
        }
        let executors = ["[0-9]", "[0-9][0-9]", "[0-9][0-9][0-9]"].map { base + "-e" + $0 }
        let names = CommandPaths.keptNames + [base] + executors + [base + "-prod"] + Array(family.parent.dropFirst(max(depth - 1, 0)))
        var segments = CommandPaths.nameTest.test(test) ? [pattern] : pattern.jsSplit("/")
        let last = segments.removeLast()
        let literal = !CommandPaths.hasGlob(last) && !last.jsIncludes("\\")
        let envFamily = CommandPaths.envFamilyStart.test(last) || (last.jsStarts("*") && CommandPaths.envWord.test(last))
        let skipsKept = !envFamily && CommandPaths.hasGlob(last) && globSkipsKept(last)
        let dotFamily = names.filter { $0.jsStarts(".env.") }
        let others = names.filter { !$0.jsStarts(".env.") && !(skipsKept && CommandPaths.keptNames.contains($0)) }
        let hits = globMayMatchAny(last, others, shell: false) || (envFamily && globMayMatchAny(last, dotFamily, shell: false))
        if (!literal || last.jsLower != CommandPaths.notKept) && hits { return true }
        return segments.contains { $0 != "" && $0 != "*" && globsIntersect($0, "data") }
    }

    private static let dbInside = JSRegex.lit(#"^data\/|\.db(-wal|-shm|-journal)?$"#, "i")

    /// An absolute path to a protected database: any `.db` file and anything in `data/`.
    func isInstallDb(_ rawPath: String) -> Bool {
        families.contains { f in installOf(rawPath, f).map { CommandPaths.dbInside.test($0.inside) } ?? false }
    }

    func mayBeInstallDb(_ rawTarget: String) -> Bool {
        CommandPaths.dbInside.test(CommandPaths.leadingDots.replaceFirst(normalize(rawTarget), ""))
    }

    private static let leadingUp = JSRegex.lit(#"^(\.\.\/)+"#)

    /// A relative path that still climbs with `..`: try the rest as an absolute path.
    private func asAbsoluteGuess(_ p: String) -> String? {
        if p.jsStarts("/") { return nil }
        let stripped = CommandPaths.leadingUp.replaceFirst(p, "")
        if stripped == p || stripped.isEmpty { return nil }
        return "/" + stripped
    }

    // Every pattern below is case-insensitive on purpose: APFS is.

    private static let sensitiveRead = [
        #"(^|\/)\.env(\.[\w-]+)?$"#, #"(^|\/)\.ssh(\/|$)"#, #"(^|\/)\.aws(\/|$)"#, #"(^|\/)\.config\/gcloud(\/|$)"#,
        #"(^|\/)\.kube\/config$"#, #"(^|\/)\.docker\/config\.json$"#, #"(^|\/)\.npmrc$"#, #"(^|\/)\.netrc$"#,
        #"^\/etc\/shadow$"#, #"^\/etc\/sudoers"#, #"^\/etc\/ssh(\/|$)"#, #"\.pem$"#, #"\.key$"#, #"\.p12$"#, #"\.pfx$"#,
        #"(^|\/)id_(rsa|dsa|ecdsa|ed25519)(\.pub)?$"#,
        #"^\/proc\/[^/]+\/(environ|cmdline|mem|maps|stack|syscall|auxv)$"#, #"^\/proc\/[^/]+\/fd(\/|$)"#, #"^\/proc\/keys$"#,
    ].map { JSRegex.lit($0, "i") }

    private static let sensitiveByName = [JSRegex.lit("secret", "i"), JSRegex.lit("credential", "i")]
    private static let logDir = JSRegex.lit(#"(^|\/)(log|logs)\/"#)
    private static let logFileName = JSRegex.lit(#"\.(log|out|err)(\.\d+)?(\.(gz|xz|bz2|zst|zip))?$"#)

    private static let forbiddenWrite = [
        #"^\/etc\/sudoers"#, #"^\/etc\/passwd$"#, #"^\/etc\/shadow$"#, #"^\/etc\/group$"#, #"^\/etc\/ssh(\/|$)"#,
        #"^\/etc\/pam\.d(\/|$)"#, #"(^|\/)\.ssh\/"#, #"^\/boot(\/|$)"#, #"^\/usr(\/|$)"#, #"^\/bin(\/|$)"#, #"^\/sbin(\/|$)"#,
        #"^\/lib\w*(\/|$)"#, #"^\/System(\/|$)"#, #"^\/Library(\/|$)"#, #"^\/dev\/(sd|nvme|disk|hd)"#,
        #"(^|\/)\.(bashrc|zshrc|bash_profile|zprofile|profile|zshenv)$"#, #"(^|\/)\.(curlrc|wgetrc)$"#, #"(^|\/)\.config\/curlrc$"#,
    ].map { JSRegex.lit($0, "i") }

    /// Files of agentic-ai that control it, kept from the original rules (relative paths).
    private static let selfProtect = [
        #"(^|\/)config\/(policy|hosts|collect)\.ya?ml$"#, #"(^|\/)src\/safety\/"#, #"(^|\/)dist\/safety\/"#,
    ].map { JSRegex.lit($0, "i") }

    /// Sensitive files when the path is inside a protected root.
    private static let selfProtectInside = [
        #"^config\/"#, #"^src\/"#, #"^dist\/"#, #"^public(\/|$)"#, #"^node_modules(\/|$)"#, #"^\.env"#,
        #"^package(-lock)?\.json$"#, #"\.db(-wal|-shm|-journal)?$"#,
    ].map { JSRegex.lit($0, "i") }

    private static let selfRead = [JSRegex.lit(#"(^|\/)config\/(policy|hosts|collect)\.ya?ml$"#, "i")]
    private static let selfReadInside = [#"^config\/"#, #"\.db(-wal|-shm|-journal)?$"#, #"^\.env"#].map { JSRegex.lit($0, "i") }

    /// Parts of the path inside each protected root holding it (non-empty only).
    private func insideInstall(_ p: String) -> [String] {
        families.compactMap { installOf(p, $0) }.map(\.inside).filter { !$0.isEmpty }
    }

    private func isSelfWrite(_ p: String) -> Bool {
        if CommandPaths.selfProtect.contains(where: { $0.test(p) }) { return true }
        return insideInstall(p).contains { inside in CommandPaths.selfProtectInside.contains { $0.test(inside) } }
    }

    private func isSelfRead(_ p: String) -> Bool {
        if CommandPaths.selfRead.contains(where: { $0.test(p) }) { return true }
        return insideInstall(p).contains { inside in CommandPaths.selfReadInside.contains { $0.test(inside) } }
    }

    private var criticalRoots: [String] {
        ["/", "/etc", "/usr", "/bin", "/sbin", "/boot", "/var", "/opt", "/home", "/root", "/dev", "/proc", "/sys",
         "/System", "/Library", "/Applications", "/private", "/Volumes", home]
    }

    func isSensitiveRead(_ rawPath: String) -> Bool {
        let p = normalize(rawPath)
        if isSelfRead(p) { return true }
        if CommandPaths.sensitiveRead.contains(where: { $0.test(p) }) { return true }
        if let guess = asAbsoluteGuess(p), CommandPaths.sensitiveRead.contains(where: { $0.test(guess) }) { return true }
        if CommandPaths.logDir.test(p) && CommandPaths.logFileName.test(p) { return false }
        return CommandPaths.sensitiveByName.contains { $0.test(p) }
    }

    func isForbiddenWrite(_ rawPath: String) -> Bool {
        let p = normalize(rawPath)
        if isSelfWrite(p) { return true }
        if CommandPaths.forbiddenWrite.contains(where: { $0.test(p) }) { return true }
        guard let guess = asAbsoluteGuess(p) else { return false }
        return isSelfWrite(guess) || CommandPaths.forbiddenWrite.contains { $0.test(guess) }
    }

    private static let variable = JSRegex.lit(#"\$\{?\w+"#)
    private static let trailingGlob = JSRegex.lit(#"\/\*+$"#)
    private static let bareTargets: Set<String> = ["*", ".", "..", "./*", "../*", "./", "../"]

    /// Whether a recursive delete target is tier 3: a system folder, the home folder, or a target that cannot be
    /// known before running (an unexpanded variable).
    func isCatastrophicDeleteTarget(_ rawTarget: String) -> Bool {
        let target = rawTarget.jsTrim
        if target.isEmpty { return false }
        if CommandPaths.variable.test(target) { return true }
        if CommandPaths.bareTargets.contains(target) { return true }
        let p = normalize(target)
        var withoutGlob = CommandPaths.trailingGlob.replaceFirst(p, "")
        if withoutGlob.isEmpty { withoutGlob = "/" }
        if criticalRoots.contains(where: { $0.jsEquals(withoutGlob) }) { return true }
        return criticalRoots.contains { root in
            root != "/" && !root.jsEquals(home) && (withoutGlob.jsEquals(root) || withoutGlob.jsStarts(root + "/"))
        }
    }

    /// The target is a system folder itself, not something below it (for `chmod -R`, `chown -R`).
    func isSystemRootItself(_ rawTarget: String) -> Bool {
        let target = rawTarget.jsTrim
        if target.isEmpty { return false }
        if CommandPaths.variable.test(target) { return true }
        if CommandPaths.bareTargets.contains(target) { return true }
        let p = normalize(target)
        var withoutGlob = CommandPaths.trailingGlob.replaceFirst(p, "")
        if withoutGlob.isEmpty { withoutGlob = "/" }
        return criticalRoots.contains { $0.jsEquals(withoutGlob) }
    }

    private static let recursiveFlag = JSRegex.lit(#"^-[a-zA-Z]*r[a-zA-Z]*$"#, "i")

    static func isRecursiveDelete(_ argv: [String]) -> Bool {
        argv.dropFirst().contains { recursiveFlag.test($0) || $0 == "--recursive" }
    }

    /// Arguments that are not flags: the targets of the command.
    static func operands(_ argv: [String]) -> [String] {
        argv.dropFirst().filter { !$0.jsStarts("-") }
    }
}
