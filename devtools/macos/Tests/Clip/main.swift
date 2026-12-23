import AppKit

// Minimal test runner (no XCTest / no packages): exits non-zero on any failure.

var failures = 0
var checks = 0
Lang.override = .vi   // the assertions below are the Vietnamese text; English is covered at the end

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL (line \(line)): \(message)")
    }
}

// MARK: ClipStore

do {
    let store = ClipStore(capacity: 3)
    check(store.isEmpty, "starts empty")
    check(store.push("a"), "push a")
    store.push("b")
    store.push("c")
    store.push("d")
    check(store.items == ["d", "c", "b"], "capacity drops the oldest: \(store.items)")

    store.push("b")
    check(store.items == ["b", "d", "c"], "duplicate moves to top, no copy: \(store.items)")

    check(!store.push(""), "empty ignored")
    check(!store.push("  \n\t "), "whitespace-only ignored")
    check(!store.push(String(repeating: "x", count: ClipStore.maxBytes + 1)), "oversize ignored")
    check(store.push(String(repeating: "x", count: ClipStore.maxBytes)), "exactly max size accepted")
    check(store.count == 3, "count stays at capacity")

    store.clear()
    store.push("1"); store.push("2"); store.push("3")       // ["3","2","1"]
    store.moveToTop(2)
    check(store.items == ["1", "3", "2"], "moveToTop: \(store.items)")
    store.moveToTop(0)
    store.moveToTop(99)
    check(store.items == ["1", "3", "2"], "moveToTop no-op for 0 / out of range")

    store.remove(at: 1)
    check(store.items == ["1", "2"], "remove: \(store.items)")
    store.remove(at: 99)
    check(store.count == 2, "remove out of range is no-op")
    check(store.item(at: 5) == nil, "item(at:) out of range is nil")

    store.clear()
    check(store.isEmpty, "clear")

    check(ClipStore(capacity: 40).capacity == ClipStore.defaultCapacity, "default capacity")
}

// MARK: ClipFilter

do {
    check(ClipFilter.shouldRecord(types: ["public.utf8-plain-text", "NSStringPboardType"]), "plain text recorded")
    check(ClipFilter.shouldRecord(types: []), "no types → allowed (then no string → nothing stored)")
    for marker in ClipFilter.doNotRecordTypes {
        check(!ClipFilter.shouldRecord(types: ["public.utf8-plain-text", marker]), "skip marker \(marker)")
    }
}

// MARK: ClipFormat

do {
    check(ClipFormat.menuTitle("hello") == "hello", "simple title")
    check(ClipFormat.menuTitle("  hello   world  ") == "hello world", "whitespace collapsed")
    check(ClipFormat.menuTitle("\n\n  first\nsecond") == "first ⏎", "first non-blank line + multi-line mark")
    check(ClipFormat.menuTitle(" \n\t ") == "(khoảng trắng)", "blank title")
    let long = String(repeating: "a", count: 80)
    check(ClipFormat.menuTitle(long) == String(repeating: "a", count: ClipFormat.menuTitleLimit) + "…", "title truncated")
    check(ClipFormat.menuTitle("Tiếng Việt có dấu") == "Tiếng Việt có dấu", "unicode kept")
    check(ClipFormat.preview("a\tb") == "a    b", "tabs expanded")

// MARK: ClipKind

check(ClipKind.of("https://example.com/a?b=1") == .link, "https link")
check(ClipKind.of("  www.example.com \n") == .link, "www link, trimmed")
check(ClipKind.of("see https://example.com") == .text, "sentence with link is text")
check(ClipKind.of("an.nguyen+tag@mail.example.vn") == .email, "email")
check(ClipKind.of("#1E90FF") == .color && ClipKind.of("#abc") == .color, "hex colours")
check(ClipKind.of("#12345") != .color, "bad hex length is not a colour")
check(ClipKind.of("1.250.000") == .number && ClipKind.of("+84 912 345 678") == .number
      && ClipKind.of("-3,5") == .number && ClipKind.of("42%") == .number, "numbers")
check(ClipKind.of("2024 là năm") == .text, "number followed by words is text")
check(ClipKind.of("func a() { return 1 }") == .code, "braces → code")
check(ClipKind.of("let a = 1;\nlet b = 2;") == .code, "semicolon lines → code")
check(ClipKind.of("Dòng một.\nDòng hai.") == .paragraph, "multi-line prose → paragraph")
check(ClipKind.of("Xin chào") == .text, "plain text")
check(ClipKind.rgb("#ff0000").map { $0.red == 1 && $0.green == 0 && $0.blue == 0 } == true, "rgb #ff0000")
check(ClipKind.rgb("#0f0").map { $0.green == 1 && $0.red == 0 } == true, "rgb short form")
check(ClipKind.rgb("hello") == nil, "rgb of non-colour")
check(ClipFormat.menuSubtitle("Xin chào") == "Văn bản · 8 ký tự", "subtitle single line")
check(ClipFormat.menuSubtitle("a\nb") == "Đoạn văn · 2 dòng · 3 ký tự", "subtitle multi-line")
    check(ClipFormat.preview(String(repeating: "z", count: 5000)).count == ClipFormat.previewLimit + 1, "preview capped")
}

// MARK: PasteboardWatcher (private, uniquely named pasteboard — the real clipboard is not touched)

do {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("local.clipstack.tests.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }

    let store = ClipStore()
    let watcher = PasteboardWatcher(pasteboard: pasteboard)
    watcher.onText = { store.push($0) }

    check(watcher.poll() == nil, "no change → nothing read")

    pasteboard.clearContents()
    pasteboard.setString("hello", forType: .string)
    check(watcher.poll() == "hello", "change recorded")
    check(store.items == ["hello"], "store got it")
    check(watcher.poll() == nil, "same change not read twice")

    let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    pasteboard.clearContents()
    pasteboard.declareTypes([.string, concealed], owner: nil)
    pasteboard.setString("p@ssw0rd", forType: .string)
    pasteboard.setData(Data(), forType: concealed)
    check(watcher.poll() == nil, "password-manager clip skipped")
    check(!store.items.contains("p@ssw0rd"), "password never stored")

    watcher.write("mine")
    check(pasteboard.string(forType: .string) == "mine", "write puts text on pasteboard")
    check(watcher.poll() == nil, "own write not re-recorded")

    watcher.isPaused = true
    pasteboard.clearContents()
    pasteboard.setString("while paused", forType: .string)
    check(watcher.poll() == nil, "paused → skipped")
    watcher.isPaused = false
    check(watcher.poll() == nil, "change made while paused is not imported after resume")
    check(!store.items.contains("while paused"), "paused clip never stored")

    pasteboard.clearContents()
    pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
    check(watcher.poll() == nil, "non-text clip ignored")

    pasteboard.clearContents()
    pasteboard.setString("after", forType: .string)
    check(watcher.poll() == "after", "recording resumes")
    check(store.items == ["after", "hello"], "final stack: \(store.items)")
}

// MARK: PasteboardWatcher.resync (translate feature's temporary ⌘C must not be recorded)

do {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("local.clipstack.tests.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    let watcher = PasteboardWatcher(pasteboard: pasteboard)
    pasteboard.clearContents()
    pasteboard.setString("selected text", forType: .string)
    pasteboard.clearContents()
    pasteboard.setString("restored clipboard", forType: .string)
    watcher.resync()
    check(watcher.poll() == nil, "resync: copy + restore not recorded")
    pasteboard.clearContents()
    pasteboard.setString("next real copy", forType: .string)
    check(watcher.poll() == "next real copy", "resync: later copies still recorded")
}

// MARK: HaikuAPI (offline: request building + fixture responses, no network)

do {
    let request = try! HaikuAPI.makeRequest(text: "Hello\nworld", apiKey: "sk-test")
    check(request.url?.absoluteString == "https://api.anthropic.com/v1/messages", "endpoint")
    check(request.httpMethod == "POST", "POST")
    check(request.value(forHTTPHeaderField: "x-api-key") == "sk-test", "api key header")
    check(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21", "api version header")
    let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
    check(body["model"] as? String == "claude-haiku-5-5", "model id")
    let output = body["output_config"] as? [String: Any] ?? [:]
    check(output["effort"] as? String == "low", "effort low")
    check((output["format"] as? [String: Any])?["type"] as? String == "json_schema", "claude reply is json")
    check(body["temperature"] == nil && body["thinking"] == nil, "no temperature / thinking fields")
    check((body["max_tokens"] as? Int ?? 0) >= 4000, "max_tokens has headroom")
    let messages = body["messages"] as? [[String: Any]] ?? []
    check(messages.count == 1 && messages[0]["content"] as? String == "Hello\nworld", "user text sent verbatim")
    check((body["system"] as? String ?? "").contains("Vietnamese"), "system prompt")

    func json(_ s: String) -> Data { Data(s.utf8) }
    let ok = json(#"{"content":[{"type":"thinking","thinking":"","signature":"x"},{"type":"text","text":"  Xin chào  "}],"stop_reason":"end_turn"}"#)
    check(HaikuAPI.parse(status: 200, data: ok) == .translated("Xin chào"), "text read by type, thinking skipped, trimmed")
    let multi = json(#"{"content":[{"type":"text","text":"Dòng 1\n"},{"type":"text","text":"Dòng 2"}],"stop_reason":"end_turn"}"#)
    check(HaikuAPI.parse(status: 200, data: multi) == .translated("Dòng 1\nDòng 2"), "text blocks joined")
    let cut = json(#"{"content":[{"type":"text","text":"Một phần"}],"stop_reason":"max_tokens"}"#)
    check(HaikuAPI.parse(status: 200, data: cut) == .translated("Một phần …"), "max_tokens marked")
    let refusal = json(#"{"content":[],"stop_reason":"refusal","stop_details":{"type":"refusal","category":null}}"#)
    check(HaikuAPI.parse(status: 200, data: refusal) == .failed("Claude từ chối dịch đoạn này."), "refusal handled")
    let empty = json(#"{"content":[{"type":"thinking","thinking":""}],"stop_reason":"end_turn"}"#)
    check(HaikuAPI.parse(status: 200, data: empty) == .failed("Claude không trả về bản dịch."), "no text block")
    let unauthorized = json(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)
    if case .failed(let m) = HaikuAPI.parse(status: 401, data: unauthorized) {
        check(m.hasPrefix("API key sai") && m.contains("invalid x-api-key"), "401 message: \(m)")
    } else { check(false, "401 must fail") }
    if case .failed(let m) = HaikuAPI.parse(status: 529, data: json(#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)) {
        check(m.hasPrefix("Máy chủ Anthropic đang bận"), "529 message: \(m)")
    } else { check(false, "529 must fail") }
    if case .failed = HaikuAPI.parse(status: 200, data: json("not json")) {} else { check(false, "garbage must fail") }
}

// MARK: OpenRouterAPI (offline: request building + fixture responses, no network)

do {
    let request = try! OpenRouterAPI.makeRequest(text: "Hello\nworld", apiKey: "sk-or-test")
    check(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions", "openrouter endpoint")
    check(request.httpMethod == "POST", "openrouter POST")
    check(request.value(forHTTPHeaderField: "authorization") == "Bearer sk-or-test", "bearer key, not a body field")
    let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
    check(body["model"] as? String == "openrouter/free", "free router model id")
    check((body["max_tokens"] as? Int ?? 0) >= 4000, "openrouter max_tokens")
    let messages = body["messages"] as? [[String: Any]] ?? []
    check(messages.count == 2 && messages[0]["role"] as? String == "system" && (messages[0]["content"] as? String ?? "").contains("\"translation\""), "same json shape as Haiku")
    check((body["response_format"] as? [String: Any])?["type"] as? String == "json_schema", "openrouter json schema")
    check(messages[1]["content"] as? String == "Hello\nworld", "openrouter user text verbatim")
    check(!(String(data: request.httpBody ?? Data(), encoding: .utf8) ?? "").contains("sk-or-test"), "key stays out of the body")

    func json(_ s: String) -> Data { Data(s.utf8) }
    let ok = json(#"{"choices":[{"message":{"role":"assistant","content":"  Xin chào  "},"finish_reason":"stop"}]}"#)
    check(OpenRouterAPI.parse(status: 200, data: ok) == .translated("Xin chào"), "string content trimmed")
    let parts = json(#"{"choices":[{"message":{"content":[{"type":"text","text":"Dòng 1"},{"type":"text","text":"Dòng 2"}]},"finish_reason":"stop"}]}"#)
    check(OpenRouterAPI.parse(status: 200, data: parts) == .translated("Dòng 1Dòng 2"), "content parts joined")
    let cut = json(#"{"choices":[{"message":{"content":"Một phần"},"finish_reason":"length"}]}"#)
    check(OpenRouterAPI.parse(status: 200, data: cut) == .translated("Một phần …"), "length marked")
    let empty = json(#"{"choices":[{"message":{"content":"  "}}]}"#)
    check(OpenRouterAPI.parse(status: 200, data: empty) == .failed("OpenRouter không trả về bản dịch."), "blank content")
    let unauthorized = json(#"{"error":{"message":"Missing Authentication header","code":401}}"#)
    if case .failed(let m) = OpenRouterAPI.parse(status: 401, data: unauthorized) {
        check(m.hasPrefix("API key sai") && m.contains("Missing Authentication header"), "openrouter 401: \(m)")
    } else { check(false, "openrouter 401 must fail") }
    if case .failed = OpenRouterAPI.parse(status: 200, data: json("not json")) {} else { check(false, "openrouter garbage must fail") }
}

// MARK: AiProxyAPI (the local port Clip now calls — no network)

do {
    let chat = try! AiProxyAPI.makeChatRequest(base: "http://127.0.0.1:4400", model: "openrouter/free", text: "Hello\nworld")
    check(chat.url?.absoluteString == "http://127.0.0.1:4400/v1/chat/completions", "chat stays on the local port")
    check(chat.value(forHTTPHeaderField: "authorization") == nil, "vendor key is not on the chat request")
    let body = (try? JSONSerialization.jsonObject(with: chat.httpBody ?? Data())) as? [String: Any] ?? [:]
    check(body["model"] as? String == "openrouter/free", "model id")
    let messages = body["messages"] as? [[String: Any]] ?? []
    check(messages.count == 2 && (messages[0]["content"] as? String ?? "").contains("\"translation\""), "system prompt kept")
    check((body["response_format"] as? [String: Any])?["type"] as? String == "json_schema", "chat request forces json")
    check(messages[1]["content"] as? String == "Hello\nworld", "user text verbatim")
    check(!(String(data: chat.httpBody ?? Data(), encoding: .utf8) ?? "").contains("sk-"), "chat body has no key")

    let key = try! AiProxyAPI.makeKeyRequest(base: "http://127.0.0.1:4400", provider: "claude", apiKey: "sk-ant-test")
    check(key.url?.absoluteString == "http://127.0.0.1:4400/api/ai/keys", "key goes to the local port")
    check(key.url?.absoluteString.contains("sk-ant-test") == false, "key stays out of the URL")
    let keyBody = (try? JSONSerialization.jsonObject(with: key.httpBody ?? Data())) as? [String: Any] ?? [:]
    check(keyBody["provider"] as? String == "claude" && keyBody["apiKey"] as? String == "sk-ant-test", "key body")

    func json(_ s: String) -> Data { Data(s.utf8) }
    let ok = json(#"{"choices":[{"message":{"content":"  Xin chào  "},"finish_reason":"stop"}]}"#)
    check(AiProxyAPI.parse(status: 200, data: ok) == .translated("Xin chào"), "proxy text trimmed")
    let cut = json(#"{"choices":[{"message":{"content":"Một phần"},"finish_reason":"length"}]}"#)
    check(AiProxyAPI.parse(status: 200, data: cut) == .translated("Một phần …"), "proxy length marked")
    let missing = json(#"{"error":{"message":"Thiếu khóa cho claude. Đặt ANTHROPIC_API_KEY.","type":"missing_key"}}"#)
    if case .failed(let m) = AiProxyAPI.parse(status: 401, data: missing) {
        check(m.hasPrefix("Cổng AI chưa có API key") && m.contains("ANTHROPIC_API_KEY"), "proxy 401: \(m)")
    } else { check(false, "proxy 401 must fail") }
    if case .failed = AiProxyAPI.parse(status: 200, data: json("not json")) {} else { check(false, "proxy garbage must fail") }
}

// MARK: Haiku term notes + dictionary entries (pure text, no network, no dictionary needed)

do {
    let plain = HaikuAPI.splitTerms("Xin chào\nthế giới")
    check(plain.translation == "Xin chào\nthế giới" && plain.terms.isEmpty, "no marker → translation only")
    let withTerms = HaikuAPI.splitTerms("Khởi động môi trường.\n@@TERMS@@\nspin up :: khởi động nhanh\n- on the fly :: ngay lúc chạy\nrác không có dấu")
    check(withTerms.translation == "Khởi động môi trường.", "translation before marker: \(withTerms.translation)")
    check(withTerms.terms == [.init(term: "spin up", meaning: "khởi động nhanh"), .init(term: "on the fly", meaning: "ngay lúc chạy")],
          "terms parsed, stray line dropped: \(withTerms.terms)")
    let onlyMarker = HaikuAPI.splitTerms("@@TERMS@@\nx :: y")
    check(onlyMarker.translation == "x :: y", "empty translation falls back to the reply without the marker: \(onlyMarker.translation)")
    let many = HaikuAPI.splitTerms("T\n@@TERMS@@\n" + (1...9).map { "t\($0) :: m" }.joined(separator: "\n"))
    check(many.terms.count == HaikuAPI.maxTerms, "terms capped at \(HaikuAPI.maxTerms)")
    check(HaikuAPI.systemPrompt.contains("\"translation\"") && HaikuAPI.systemPrompt.contains("\"terms\"") && HaikuAPI.systemPrompt.contains("Vietnamese") && HaikuAPI.systemPrompt.contains("word by word"), "prompt names the json keys and stays word by word")
    let pair = HaikuAPI.prompt(from: "Japanese", to: "English")
    check(pair.contains("Japanese") && pair.contains("English") && pair.contains("\"translation\""), "prompt takes the language pair")
    let jsonReply = #"{"translation":"Chúng ta sẽ băng qua","terms":[{"term":"cross that bridge","gloss":"băng qua cây cầu đó","other":"tính khi tới lúc"},{"term":"x","gloss":"","other":""}]}"#
    if case .ready(let text, let terms) = HaikuAPI.decode(jsonReply) {
        check(text == "Chúng ta sẽ băng qua", "json translation: \(text)")
        check(terms == [.init(term: "cross that bridge", meaning: "băng qua cây cầu đó | tính khi tới lúc")], "empty term dropped: \(terms)")
    } else { check(false, "json reply must decode") }
    let fenced = "```json\n{\"translation\":\"Xin chào\",\"terms\":[]}\n```"
    if case .ready(let text, let terms) = HaikuAPI.decode(fenced) {
        check(text == "Xin chào" && terms.isEmpty, "fenced json: \(text)")
    } else { check(false, "fenced json must decode") }
    if case .unreadable = HaikuAPI.decode("{not json") {} else { check(false, "broken json must not be shown") }
    if case .ready(let text, _) = HaikuAPI.decode("Xin chào") {
        check(text == "Xin chào", "plain sentence still shown")
    } else { check(false, "plain sentence must decode") }

    let setUp = DictEntry.parse("set up | ,set 'ʌp | động từ 1 yết lên; nêu lên 2 đưa ra (một thuyết) 3 thành lập; mở ▸ he wants to set up a business anh ấy muốn mở doanh nghiệp ▸ x y 4 thu xếp 5 chuẩn bị từ đồng nghĩa establish, found, launchtừ trái nghĩa abolish")
    check(setUp?.head == "set up" && setUp?.ipa == ",set 'ʌp", "head + IPA: \(String(describing: setUp))")
    check(setUp?.groups.first?.pos == "động từ" && setUp?.groups.first?.senses.count == DictEntry.maxSenses, "senses capped")
    check(setUp?.groups.first?.senses[2] == .init(text: "thành lập; mở", example: "he wants to set up a business anh ấy muốn mở doanh nghiệp"),
          "first example kept: \(String(describing: setUp?.groups.first?.senses))")
    check(setUp?.synonyms == "establish, found, launch", "synonyms cut before antonyms: \(String(describing: setUp?.synonyms))")
    let running = DictEntry.parse("running | 'rʌniη | danh từ 1 cuộc chạy đua 2 sự chạy tính từ 1 đang chạy ▸ a running jump cú nhảy 2 liên tục")
    check(running?.groups.map(\.pos) == ["danh từ", "tính từ"], "two word classes: \(String(describing: running?.groups.map(\.pos)))")
    let noIPA = DictEntry.parse("give up động từ 1 bỏ; từ bỏ ▸ give up hope từ bỏ hi vọng 2 ngưng")
    check(noIPA?.head == "give up" && noIPA?.ipa == nil && noIPA?.groups.first?.senses.count == 2, "phrase without IPA: \(String(describing: noIPA))")
    check(DictEntry.parse("ran | ran | 1 Resound widely. ▸ Pháo nổ ran Fire-crackers exploded.") == nil, "Vietnamese → English entry rejected")
    check(DictEntry.parse("ngoại động từ 1 x") == nil, "no head word → nil")
    let ngoai = DictEntry.parse("run | rʌn | ngoại động từ 1 điều hành")
    check(ngoai?.groups.first?.pos == "ngoại động từ", "longest word class wins: \(String(describing: ngoai?.groups.first?.pos))")

    check(WordLookup.isLookupCandidate("set up") && WordLookup.isLookupCandidate("ephemeral"), "1–3 words looked up")
    check(!WordLookup.isLookupCandidate("out of the blue"), "4 words: translation only")
    check(!WordLookup.isLookupCandidate("x") && !WordLookup.isLookupCandidate("v1.2") && !WordLookup.isLookupCandidate("https://a.b"), "not words")
}

// MARK: VaultName (Két: env-style names)

do {
    check(VaultName.normalize("  github-token ") == "GITHUB_TOKEN", "trim, upper case, dash → _")
    check(VaultName.normalize("$db.prod url") == "DB_PROD_URL", "leading $ dropped, dot and space → _")
    check(VaultName.isValid("GITHUB_TOKEN") && VaultName.isValid("_X1"), "valid names")
    check(!VaultName.isValid("") && !VaultName.isValid("1TOKEN") && !VaultName.isValid("TÔKEN") && !VaultName.isValid("A=B"), "invalid names")
    check(!VaultName.isValid(String(repeating: "A", count: VaultName.maxLength + 1)), "too long")
    check(VaultName.problem("GITHUB_TOKEN") == nil, "no problem for a good name")
    check(VaultName.problem("") != nil && VaultName.problem("9X")?.contains("số") == true, "problems are explained")
    check(VaultKind.guess("GITHUB_TOKEN") == .token && VaultKind.guess("OPENAI_API_KEY") == .apiKey, "guess token, api key")
    check(VaultKind.guess("DB_PASSWORD") == .password && VaultKind.guess("DATABASE_URL") == .connection, "guess password, connection")
    check(VaultKind.guess("SSH_PRIVATE_KEY") == .privateKey && VaultKind.guess("STRIPE_SECRET") == .token, "private key beats KEY; SECRET → token")
    check(VaultKind.guess("MONKEY") == .other, "whole words only: MONKEY is not a KEY")
    check(VaultKind.of(stored: "password", name: "X_TOKEN") == [.password] && VaultKind.of(stored: nil, name: "X_TOKEN") == [.token], "stored kind wins, else guess")
    check(VaultKind.encode([.token, .apiKey]) == "api-key,token", "several kinds, fixed order")
    check(VaultKind.of(stored: "token, api-key,bogus", name: "X") == [.apiKey, .token], "parse several, skip unknown")
    check(VaultKind.of(stored: "bogus", name: "DB_URL") == [.connection], "nothing known → guess")
    // A vault value is written with the concealed marker, so the history must skip it.
    check(!ClipFilter.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), "concealed value not recorded")
}

// MARK: PublicVault (Két, public side: pure rules only, the file is not touched)

do {
    let a = PublicEntry(name: "TRON_ADDR", value: "TXYZ", note: "", modified: 1)
    let b = PublicEntry(name: "SSH_PUB", value: "ssh-ed25519 AAAA", note: "laptop", modified: 2)
    let list = PublicVault.upserting(PublicVault.upserting([], a), b)
    check(list.map(\.name) == ["TRON_ADDR", "SSH_PUB"], "upsert adds new names at the end: \(list.map(\.name))")
    let replaced = PublicVault.upserting(list, PublicEntry(name: "TRON_ADDR", value: "TNEW", note: "x", modified: 3))
    check(replaced.count == 2 && replaced[0].value == "TNEW" && replaced[1] == b, "upsert replaces in place: \(replaced)")
    check(!PublicVault.looksSecret(name: "SSH_PUB", value: "ssh-ed25519 AAAAC3Nza"), "an SSH public key is fine")
    check(!PublicVault.looksSecret(name: "TRON_ADDR", value: "TJRabPrwbZy45sbavfcjinPJC18kjpRTv8"), "a wallet address is fine")
    check(PublicVault.looksSecret(name: "DEPLOY", value: "-----BEGIN OPENSSH PRIVATE KEY-----\nabc"), "a private key block is a secret")
    check(PublicVault.looksSecret(name: "OPENAI", value: "sk-proj-abc"), "an sk- key is a secret")
    check(PublicVault.looksSecret(name: "GITHUB_TOKEN", value: "abc"), "a TOKEN name is a secret")
    check(PublicVault.looksSecret(name: "WALLET_SEED", value: "abandon abandon"), "a SEED name is a secret")
}

// MARK: SelectionDecode (translate hotkey decodes machine values instead of translating them)

do {
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    func dec(_ s: String, off: Set<String> = []) -> Decoded? { SelectionDecode.decode(s, now: now, zone: hcm, disabled: off) }

    let ts = dec(" 1731200000 \n")
    check(ts?.kind == "Timestamp (giây)", "seconds timestamp: \(String(describing: ts?.kind))")
    check(ts?.copy == "2024-11-10 07:53:20 +07:00", "copies local time: \(String(describing: ts?.copy))")
    check(ts?.rows.contains { $0.label == "UTC" && $0.value == "2024-11-10 00:53:20" } == true, "UTC row")
    check(ts?.rows.contains { $0.label == "Tương đối" && $0.value.hasSuffix("trước") } == true, "relative row in the past")
    check(dec("1731200000123")?.kind == "Timestamp (mili-giây)", "milliseconds")
    check(dec("0912345678") == nil, "a phone number is not a time (year out of range)")
    check(dec("12345") == nil, "short numbers are left to translation")

    let oid = dec(#"ObjectId("673004000000000000000000")"#)
    check(oid?.kind == "Mongo ObjectId" && oid?.copy == "2024-11-10 07:53:20 +07:00", "ObjectId creation time: \(String(describing: oid?.copy))")

    // {"alg":"HS256","typ":"JWT"} . {"sub":"42","exp":1900000000}
    let jwt = dec("Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiI0MiIsImV4cCI6MTkwMDAwMDAwMH0.c2ln")
    check(jwt?.kind == "JWT", "JWT recognised")
    check(jwt?.rows.first?.value.hasPrefix("Còn hạn") == true, "JWT still valid: \(String(describing: jwt?.rows.first))")
    check(jwt?.rows.contains { $0.label == "sub · Chủ thể" && $0.value == "42" } == true, "claim with its Vietnamese name")
    check(jwt?.copy.contains("\"sub\" : \"42\"") == true, "copies the pretty payload")

    check(dec(#"{"b":1,"a":[1,2]}"#)?.kind == "JSON · 2 khoá", "JSON object")
    check(dec(#"{"b":1,"a":"#) == nil, "broken JSON is not decoded")

    let b64 = dec("eGluIGNow6Bv")
    check(b64?.kind == "Base64" && b64?.copy == "xin chào", "Base64 text: \(String(describing: b64?.copy))")
    check(dec("eyJhIjoxfQ==")?.kind == "Base64 · JSON", "Base64 that holds JSON")
    check(dec("translation") == nil && dec("Hello world") == nil, "ordinary words still go to translation")
    check(dec("internationalization") == nil, "a long word that decodes to binary is not Base64")

    check(dec("a%20b%26c%3D%C4%91")?.copy == "a b&c=đ", "percent-encoding")
    check(dec("100% sure") == nil, "a lone % is not percent-encoding")

    // TRON: USDT contract, base58 ↔ hex
    let usdt = "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t", usdtHex = "41a614f803b6fd780986a42c78ec9c7f77e6ded13c"
    let addr = dec(usdt)
    check(addr?.kind == "Địa chỉ TRON" && addr?.copy == usdtHex, "TRON address → hex: \(String(describing: addr?.copy))")
    check(addr?.rows.contains { $0.value == "0xa614f803b6fd780986a42c78ec9c7f77e6ded13c" } == true, "EVM form")
    check(addr?.links.map(\.url) == ["https://tronscan.org/#/address/\(usdt)", "https://nile.tronscan.org/#/address/\(usdt)"], "address links")
    check(dec(usdtHex.uppercased().replacingOccurrences(of: "41A6", with: "41a6"))?.rows.contains { $0.value == usdt } == true, "hex 41… → base58")
    check(dec("TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6u")?.kind != "Địa chỉ TRON", "one wrong character fails the checksum")
    check(TronDecode.base58Address(fromHex: usdtHex) == usdt && TronDecode.hexAddress(fromBase58: usdt) == usdtHex, "round trip")
    check(dec(usdt, off: ["tron.address"])?.kind != "Địa chỉ TRON", "switched-off rule falls through")

    let tx = String(repeating: "ab", count: 32)
    check(dec(tx)?.kind == "Giao dịch TRON" && dec("0x" + tx.uppercased())?.copy == tx, "64-hex transaction, with 0x and uppercase")
    check(dec(tx)?.links.map(\.url) == ["https://tronscan.org/#/transaction/\(tx)", "https://nile.tronscan.org/#/transaction/\(tx)"], "transaction links")
    check(dec(tx)?.caution != nil && dec(tx)?.rows.count == 1, "private-key caution, not a row")
    let block = dec("00000000054aa9ffd2acfa25f408edad18589fb56edef2dc6233e4243d9eaef9")   // mainnet block 88779263
    check(block?.kind == "Block TRON #88779263" && block?.links.first?.url == "https://tronscan.org/#/block/88779263", "block ID → number: \(String(describing: block?.kind))")
    check(block?.caution == nil, "a block ID is not a private key")
    check(dec(String(repeating: "0", count: 64))?.kind == "Giao dịch TRON", "block number 0 is not a block")
    check(dec(String(tx.dropLast()))?.kind != "Giao dịch TRON", "63 hex is not a hash")
    check(dec(tx + "a")?.kind != "Giao dịch TRON", "65 hex is not a hash")
    check(dec(tx, off: ["tron.hash"])?.kind != "Giao dịch TRON", "hash rule can be switched off")
    check(dec("673004000000000000000000")?.kind == "Mongo ObjectId", "24 hex stays an ObjectId")

    // File path: only paths that exist (injected), opened at the line
    DevDecode.fileExists = { p in (p == "/repo/src/App.swift" || p == "/repo/src", p == "/repo/src") }
    let file = dec("/repo/src/App.swift:42:7")
    check(file?.kind == "Đường dẫn file" && file?.copy == "/repo/src/App.swift", "file path: \(String(describing: file?.kind))")
    check(file?.links.first?.url == "cursor://file/repo/src/App.swift:42:7", "Cursor at line and column: \(String(describing: file?.links.first?.url))")
    check(file?.links.last?.url == "reveal:/repo/src/App.swift", "reveal in Finder")
    check(dec("/repo/src")?.kind == "Đường dẫn thư mục", "folder path")
    check(dec("/not/here.swift:3") == nil, "a path that does not exist is left alone")
    check(dec("and/or something") == nil, "a sentence with a slash is not a path")

    // Date as text
    let iso = dec("2024-11-10T00:53:20Z")
    check(iso?.kind == "Ngày giờ (ISO 8601)" && iso?.copy == "2024-11-10 07:53:20 +07:00", "ISO date: \(String(describing: iso?.copy))")
    check(iso?.rows.contains { $0.value == "1731200000" } == true, "ISO date → Unix seconds")
    check(dec("2024-11-10T07:53:20.123+07:00")?.rows.contains { $0.value == "1731200000123" } == true, "fractional seconds with offset → ms")
    check(dec("Sun, 10 Nov 2024 00:53:20 +0000")?.kind == "Ngày giờ (RFC 2822)", "RFC 2822 date")
    check(dec("2024-11-10 07:53:20")?.copy == "2024-11-10 07:53:20 +07:00", "no zone: read as local time")
    check(dec("2024-13-45") == nil, "an impossible date is not a date")

    // Colour
    let col = dec("#4A4FB0")
    check(col?.kind == "Màu" && col?.copy == "#4A4FB0" && col?.swatch?.count == 4, "hex colour with swatch")
    check(col?.rows.contains { $0.value == "rgb(74 79 176)" } == true, "hex → rgb")
    check(dec("rgb(74, 79, 176)")?.copy == "#4A4FB0", "rgb() → hex")
    check(dec("hsl(0, 100%, 50%)")?.copy == "#FF0000", "hsl() → hex")
    check(dec("#fff8")?.copy == "#FFFFFF88", "short hex with alpha")
    check(dec("#123")?.kind != "Màu", "#123 is an issue number, not a colour")

    // Object that is almost JSON, and JSON opens on its own
    let obj = dec("{name: 'Hoa', ok: True, n: 1e3, list: [1, 2,], none: None, // note\n}")
    check(obj?.kind == "Object → JSON · 5 khoá" && obj?.autoOpen == true, "JS/Python object: \(String(describing: obj?.kind))")
    check(obj?.copy.contains("\"name\" : \"Hoa\"") == true && obj?.copy.contains("\"none\" : null") == true, "converted values")
    check(dec("{a: foo()}") == nil || dec("{a: foo()}")?.kind.hasPrefix("Object") == false, "code is not an object")
    check(dec(#"{"a":1}"#)?.autoOpen == true, "JSON opens the panel at once")
    check(dec("#4A4FB0", off: ["dev.color"])?.kind != "Màu", "colour rule can be switched off")
}

do {
    // The character library: what is kept, what is refused, and the text that is copied.
    for lang in [Lang.en, .vi] {
        Lang.override = lang
        for c in SavedCharacter.builtIn {
            check(c.isValid && c.trimmed == c && c.whole.contains(c.prompt) && c.whole.contains(c.job) && c.whole.contains(c.personality), "nhân vật có sẵn \(c.id) (\(lang)) hợp lệ, chép đủ ba phần")
        }
    }
    check(SavedCharacter.builtIn.map(\.id) == ["coordinator", "security", "performance", "dedupe-reviewer"], "bốn nhân vật có sẵn, id không đổi")
    Lang.override = .vi
    let hero = SavedCharacter(id: "a", name: "  Biên tập\nviên ", personality: " kỹ tính ", job: "", prompt: "Dòng 1\n\nDòng 2\n")
    let kept = SavedCharacter.saving(hero, in: [.coordinator]) ?? []
    check(kept.count == 2 && kept[1].name == "Biên tập viên" && kept[1].prompt == "Dòng 1\n\nDòng 2", "lưu nhân vật: tên một dòng, prompt giữ xuống dòng")
    check(kept[1].whole == "Bạn là: Biên tập viên.\n\nTính cách: kỹ tính\n\nDòng 1\n\nDòng 2", "phần để trống thì không ghi vào prompt chép ra")
    var hero2 = hero; hero2.job = "sửa bài"
    check(SavedCharacter.saving(hero2, in: kept).map { $0.count == 2 && $0[1].job == "sửa bài" } == true, "lưu lại cùng id thì thay tại chỗ")
    check(SavedCharacter.saving(SavedCharacter(id: "b", name: " ", prompt: "x"), in: []) == nil && SavedCharacter.saving(SavedCharacter(id: "b", name: "B"), in: []) == nil, "thiếu tên hoặc cả ba phần trống thì không lưu")
    check(SavedCharacter.saving(SavedCharacter(id: "b", name: "B", prompt: String(repeating: "a", count: SavedCharacter.longestPrompt + 1)), in: []) == nil, "quá dài thì từ chối, không cắt âm thầm")
    let full = (0..<SavedCharacter.most).map { SavedCharacter(id: "\($0)", name: "N", job: "x") }
    check(SavedCharacter.saving(hero, in: full) == nil && SavedCharacter.saving(SavedCharacter(id: "3", name: "Mới", job: "x"), in: full)?.count == SavedCharacter.most, "đủ số thì không thêm, vẫn sửa được")
    check((try? JSONDecoder().decode([SavedCharacter].self, from: JSONEncoder().encode(kept))) == kept, "ghi ra đọc lại như cũ")
    // Built-in ones that came later reach a library saved before them, once.
    let stock = SavedCharacter.builtIn
    check(SavedCharacter.adding(stock, to: kept, given: ["coordinator"]).map(\.id) == ["coordinator", "a", "security", "performance", "dedupe-reviewer"], "kho đã lưu từ trước nhận thêm nhân vật mới, xếp cuối")
    check(SavedCharacter.adding(stock, to: [hero], given: ["coordinator"]).map(\.id) == ["a", "security", "performance", "dedupe-reviewer"], "đã xoá điều phối viên thì không tự quay lại")
    check(SavedCharacter.adding(stock, to: [hero], given: stock.map(\.id)) == [hero], "nhân vật có sẵn đã đưa một lần, xoá rồi thì thôi")
    check(SavedCharacter.adding(stock, to: full, given: []).count == SavedCharacter.most, "kho đầy thì không vượt giới hạn")
}

// English text: the same functions with the language switched.
Lang.override = .en
check(ClipKind.link.label == "Link" && ClipKind.paragraph.label == "Paragraph", "English kind labels")
check(ClipFormat.menuSubtitle("a\nb") .contains("2 lines") && ClipFormat.menuSubtitle("abc").hasSuffix("3 characters"), "English subtitle with plurals")
check(VaultName.problem("") == "No name yet." && VaultKind.password.label == "Password", "English vault text")
let enNow = Date(timeIntervalSince1970: 1_700_000_000)
if let d = SelectionDecode.decode("1700000000", now: enNow.addingTimeInterval(7200), zone: TimeZone(identifier: "UTC")!) {
    check(d.kind == "Timestamp (seconds)" && d.rows.contains { $0.label == "Relative" && $0.value == "2 hours ago" }, "English decode: \(d)")
} else { check(false, "English decode returned nil") }
Lang.override = .vi

print(failures == 0 ? "OK — \(checks) checks passed" : "\(failures)/\(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
