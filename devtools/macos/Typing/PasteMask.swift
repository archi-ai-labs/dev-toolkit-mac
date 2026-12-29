import Foundation

/// Which of the two a clip with a secret in it is pasted as from the stack (⌘⇧V): masked, or real. Pure.
/// Plain ⌘V is macOS's own and is not touched.
enum PasteMask {
    /// What the app being pasted into is, as far as it matters for a secret.
    enum Place: String {
        case chat      // people or an AI read it: masked
        case terminal  // a command needs the real key
        case browser   // could be either, and the address is not looked at: real, and said so
        case other     // an editor, a settings window, anything unknown: real
    }

    private static let chats: Set<String> = [
        "com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex", "ai.perplexity.mac", "com.google.gemini", "com.quora.poe.electron",
        "com.tinyspeck.slackmacgap", "ru.keepcoder.telegram", "org.telegram.desktop", "com.tdesktop.telegram", "com.vng.zalo", "com.apple.mobilesms",
        "com.hnc.discord", "net.whatsapp.whatsapp", "com.facebook.archon", "com.microsoft.teams2", "com.microsoft.teams", "org.whispersystems.signal-desktop",
        "jp.naver.line.mac", "com.viber.osx", "com.apple.mail", "com.microsoft.outlook", "com.readdle.sparkdesktop", "com.electron.lark", "com.lmstudio.app", "us.zoom.xos",
    ]
    static func place(_ bundle: String) -> Place {
        let id = bundle.lowercased()
        if chats.contains(id) { return .chat }
        if AppKind.isTerminal(id) { return .terminal }
        if AppKind.isBrowser(id) { return .browser }
        return .other
    }

    static func masksFirst(_ place: Place) -> Bool { place == .chat }
}

/// Kinds of app that both halves of Typing ask about, by bundle id in lower case.
enum AppKind {
    private static let terminals: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.warp-stable", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty",
        "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby", "com.termius-dmg.mac", "com.raphaelamorim.rio",
    ]
    private static let editors: Set<String> = [
        "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.zed", "com.apple.dt.xcode",
        "com.sublimetext.4", "com.sublimetext.3", "org.vim.macvim", "org.gnu.emacs", "com.google.android.studio", "com.panic.nova", "com.neovide.neovide",
        "com.sequelpro.sequelpro", "com.tinyapp.tableplus", "com.postmanlabs.mac",
    ]
    private static let browsers = ["com.google.chrome", "com.apple.safari", "org.mozilla.", "com.microsoft.edgemac", "com.brave.browser", "company.thebrowser.",
                                   "com.vivaldi.", "com.operasoftware.", "org.chromium.", "app.zen-browser.", "com.kagi.", "com.openai.atlas", "ai.perplexity.comet", "com.coccoc."]

    static func isTerminal(_ id: String) -> Bool { terminals.contains(id.lowercased()) }
    /// Commands and code are typed here, so letters should come out as they are.
    static func isCode(_ id: String) -> Bool {
        let id = id.lowercased()
        return terminals.contains(id) || editors.contains(id) || id.hasPrefix("com.jetbrains.")
    }
    static func isBrowser(_ id: String) -> Bool { let id = id.lowercased(); return browsers.contains(where: id.hasPrefix) }
}
