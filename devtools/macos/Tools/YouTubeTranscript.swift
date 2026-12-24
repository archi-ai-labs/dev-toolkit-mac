import AppKit
import Foundation
import WebKit

// Dev › YouTube: the subtitles of a video, ported from youtube-transcript (archimonde12) and the npm package it uses.
// The page runs as file:// and cannot call YouTube, so the request goes from here: YouTube's InnerTube player API
// (as the Android app) lists the caption tracks, then the chosen track's timedtext XML is read. Nothing is kept.
// The summary goes to the AI chosen for the buddy, with its key from the Vault, as the buddy would send it.

extension YouTubeTranscript {
    struct Problem: Error { var message: String }

    // MARK: Network

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    struct Video { var id: String; var title: String; var author: String; var seconds: Int; var tracks: [Track] }

    static func video(_ id: String) async throws -> Video {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("com.google.android.youtube/\(clientVersion) (Linux; U; Android 14)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["context": ["client": ["clientName": "ANDROID", "clientVersion": clientVersion]], "videoId": id])
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch { throw Problem(message: L("YouTube did not answer. Check the connection.", "YouTube không trả lời. Kiểm tra kết nối mạng.")) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw Problem(message: L("YouTube is limiting requests from this network. Try again later.", "YouTube đang giới hạn yêu cầu từ mạng này. Thử lại sau.")) }
        guard status == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Problem(message: L("YouTube answered HTTP \(status).", "YouTube trả HTTP \(status)."))
        }
        let play = j["playabilityStatus"] as? [String: Any]
        if let st = play?["status"] as? String, st != "OK" {
            let why = (play?["reason"] as? String).map { " (\($0))" } ?? ""
            throw Problem(message: L("This video can't be read: it is private, removed or limited.", "Không đọc được video này: video riêng tư, đã gỡ hoặc bị giới hạn.") + why)
        }
        let d = j["videoDetails"] as? [String: Any]
        let raw = ((j["captions"] as? [String: Any])?["playerCaptionsTracklistRenderer"] as? [String: Any])?["captionTracks"] as? [[String: Any]] ?? []
        let tracks: [Track] = raw.compactMap { t in
            guard let code = t["languageCode"] as? String, let url = t["baseUrl"] as? String else { return nil }
            let n = t["name"] as? [String: Any]
            let name = (n?["simpleText"] as? String) ?? ((n?["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()) ?? code
            return Track(code: code, name: name, auto: (t["kind"] as? String) == "asr", url: url)
        }
        return Video(id: id, title: d?["title"] as? String ?? id, author: d?["author"] as? String ?? "", seconds: Int(d?["lengthSeconds"] as? String ?? "") ?? 0, tracks: tracks)
    }

    static func cues(_ track: Track) async throws -> [Cue] {
        // The address comes from YouTube's answer: only a YouTube host is called with it.
        guard let u = URL(string: track.url), u.scheme == "https", let host = u.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com") else {
            throw Problem(message: L("YouTube gave an unexpected subtitle address.", "YouTube trả địa chỉ phụ đề lạ."))
        }
        var req = URLRequest(url: u)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req), (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem(message: L("The subtitles could not be downloaded.", "Không tải được phụ đề."))
        }
        let cues = parse(String(decoding: data, as: UTF8.self))
        if cues.isEmpty { throw Problem(message: L("This subtitle track is empty.", "Bản phụ đề này trống.")) }
        return cues
    }

    // MARK: Summary with the buddy's AI

    static let summaryLimit = 60_000

    /// The AI chosen for the buddy, or why there is none.
    @MainActor static func summaryAI() -> (ChatProvider?, String) {
        let p = ChatProviders.find(BuddySettings.provider)
        if p is OfflineProvider { return (nil, L("Choose an AI for the buddy first (/ai in its chat).", "Chọn AI cho buddy trước đã (gõ /ai trong khung chat).")) }
        return (p, p.stays ? L("\(p.name), on this Mac", "\(p.name), trên máy này") : L("\(p.name) (\(p.company))", "\(p.name) (\(p.company))"))
    }

    @MainActor static func summarize(title: String, text: String) async throws -> String {
        let (ai, why) = summaryAI()
        guard let ai else { throw Problem(message: why) }
        var key = ""
        // Finds where it listens, and that it still keeps the words on this Mac.
        if let own = ai as? LocalProvider, await LocalAI.shared.check(own.engine) == .spread {
            throw Problem(message: L("oMLX shares its work with other Macs, so nothing was sent.", "oMLX đang chạy chung với máy khác nên chưa gửi gì."))
        }
        if ai.needsKey {
            guard let name = BuddySettings.keyName(ai.id) else { throw Problem(message: L("The buddy's AI has no key yet. Add it in the buddy's chat.", "AI của buddy chưa có khoá. Thêm trong khung chat của buddy.")) }
            let read: String? = await withCheckedContinuation { c in VaultMemory.secret(name) { c.resume(returning: $0) } }
            guard let read, let usable = ai.usable(read) else { throw Problem(message: L("Couldn't read \(name) from the Vault.", "Không đọc được \(name) từ Két.")) }
            key = usable
        } else if let own = BuddySettings.keyName(ai.id) {   // oMLX, when it asks for a key
            key = await withCheckedContinuation { c in VaultMemory.secret(own) { c.resume(returning: $0) } } ?? ""
        }
        let cut = text.count > summaryLimit
        let body = String(text.prefix(summaryLimit))
        let ask = L("Summarize the subtitles of the YouTube video “\(title)”.", "Tóm tắt phụ đề video YouTube “\(title)”.")
            + (cut ? L(" Only the first part is given.", " Chỉ có phần đầu của phụ đề.") : "") + "\n\n" + body
        let system = L("You summarize video subtitles. Write in English: a two-sentence overview, then the main points as a short bulleted list with their [mm:ss] time when the text has one. Plain Markdown, no preamble.",
                       "Bạn tóm tắt phụ đề video. Viết bằng tiếng Việt: hai câu tổng quan, rồi các ý chính thành danh sách gạch đầu dòng ngắn, kèm mốc [mm:ss] nếu phụ đề có. Markdown đơn giản, không mở đầu dài dòng.")
        let req = try ai.chatRequest([ChatTurn(role: .user, text: ask)], key: key, system: system)
        // A model on this Mac: past any proxy, and never on to another address.
        let (bytes, response) = try await (ai.stays ? LocalAI.session : URLSession.shared).bytes(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data()
            for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
            throw Problem(message: ai.problem(status: status, body: data))
        }
        var out = "", meter = AIMeter(), ended = false
        defer { AISpend.shared.add(meter, id: ai.id, stays: ai.stays) }
        do {
            for try await line in bytes.lines {
                meter.take(line)
                if !ended {
                    switch ai.read(line: line) {
                    case .text(let t): out += t
                    case .end(let note):
                        if let note { out += "\n\n" + note }
                        ended = true
                        // The counts may follow the last words; a server that sends none is not waited for.
                        if !meter.done { let task = bytes.task; Task { try? await Task.sleep(for: .seconds(2)); task.cancel() } }
                    case .failed(let m): throw Problem(message: m)
                    case nil: break
                    }
                }
                if ended, meter.done { break }
            }
        } catch where ended {}
        if out.isEmpty { throw Problem(message: L("The AI returned nothing.", "AI không trả về gì.")) }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The page's `youtube` handler: `{get: url, lang?}`, `{summarize: text, title}`, `{save: text, name, ext}`, `{ai: true}`.
final class YouTubeBridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = m.body as? [String: Any] else { return replyHandler(nil, "unknown message") }
        MainActor.assumeIsolated {
            if body["ai"] != nil {
                let (ai, label) = YouTubeTranscript.summaryAI()
                return replyHandler(["ok": ai != nil, "label": label, "local": ai?.stays ?? false], nil)
            }
            if let input = body["get"] as? String {
                guard let id = YouTubeTranscript.videoId(input) else {
                    return replyHandler(["error": L("Paste a YouTube link or an 11-character video id.", "Dán link YouTube hoặc mã video 11 ký tự.")], nil)
                }
                let want = body["lang"] as? String
                Task { @MainActor in
                    do {
                        let v = try await YouTubeTranscript.video(id)
                        guard let track = YouTubeTranscript.choose(v.tracks, want: want) else {
                            return replyHandler(["error": L("This video has no subtitles.", "Video này không có phụ đề."), "title": v.title], nil)
                        }
                        let cues = try await YouTubeTranscript.cues(track)
                        replyHandler([
                            "id": v.id, "title": v.title, "author": v.author, "seconds": v.seconds,
                            "lang": track.code, "auto": track.auto,
                            "tracks": v.tracks.map { ["code": $0.code, "name": $0.name, "auto": $0.auto] },
                            "cues": cues.map { ["t": $0.start, "s": $0.text] },
                            "timed": YouTubeTranscript.timed(cues), "plain": YouTubeTranscript.plain(cues), "srt": YouTubeTranscript.srt(cues),
                        ], nil)
                    } catch let p as YouTubeTranscript.Problem {
                        replyHandler(["error": p.message], nil)
                    } catch {
                        replyHandler(["error": error.localizedDescription], nil)
                    }
                }
                return
            }
            if let text = body["summarize"] as? String {
                Task { @MainActor in
                    do { replyHandler(["text": try await YouTubeTranscript.summarize(title: body["title"] as? String ?? "", text: text)], nil) }
                    catch let p as YouTubeTranscript.Problem { replyHandler(["error": p.message], nil) }
                    catch { replyHandler(["error": error.localizedDescription], nil) }
                }
                return
            }
            if let text = body["save"] as? String {
                let ext = ["txt", "srt", "md"].contains(body["ext"] as? String ?? "") ? body["ext"] as! String : "txt"
                let name = (body["name"] as? String ?? "subtitles").replacingOccurrences(of: #"[/:\\?%*|"<>]"#, with: "-", options: .regularExpression).prefix(80)
                let panel = NSSavePanel()
                panel.nameFieldStringValue = "\(name).\(ext)"
                panel.canCreateDirectories = true
                NSApp.activate(ignoringOtherApps: true)
                guard panel.runModal() == .OK, let url = panel.url else { return replyHandler(["saved": false], nil) }
                do { try text.write(to: url, atomically: true, encoding: .utf8); replyHandler(["saved": true, "name": url.lastPathComponent], nil) }
                catch { replyHandler(["error": error.localizedDescription], nil) }
                return
            }
            replyHandler(nil, "unknown message")
        }
    }
}
