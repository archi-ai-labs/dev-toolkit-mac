import Foundation

// Dev › YouTube: video ids, subtitle XML in both formats, and the text, SRT and per-minute outputs.

var failed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { failed += 1; print("FAIL line \(line): \(what)") }
}
typealias Y = YouTubeTranscript

// Video ids
let id = "jNQXAC9IVRw"
for link in [id, "https://www.youtube.com/watch?v=\(id)", "www.youtube.com/watch?feature=share&v=\(id)&t=5s", "https://youtu.be/\(id)?si=abc",
             "https://m.youtube.com/watch?v=\(id)", "https://www.youtube.com/shorts/\(id)", "https://www.youtube.com/embed/\(id)",
             "https://www.youtube.com/live/\(id)?feature=x", "  https://youtube.com/watch?v=\(id)  ", "https://music.youtube.com/watch?v=\(id)"] {
    check(Y.videoId(link) == id, "id from \(link)")
}
for bad in ["", "hello", "jNQXAC9IVR", "https://vimeo.com/watch?v=\(id)", "https://evil.com/?v=\(id)", "https://youtube.com.evil.com/watch?v=\(id)",
            "https://www.youtube.com/watch?v=short", "https://www.youtube.com/", "javascript:alert(1)"] {
    check(Y.videoId(bad) == nil, "no id from \(bad)")
}

// srv3, as YouTube sends it now: <p t d>, words in <s>, line breaks inside
let srv3 = """
<?xml version="1.0" encoding="utf-8" ?><timedtext format="3">
<body>
<p t="1200" d="2160">All right, so here we are,
in front of the elephants</p>
<p t="5318" d="3000"><s>the</s><s t="200"> cool</s><s t="400"> thing</s></p>
<p t="9000" d="10"></p>
<p t="61000" d="1500">Tom &amp; Jerry &#39;quoted&#39; &lt;b&gt;</p>
</body></timedtext>
"""
let a = Y.parse(srv3)
check(a.count == 3, "srv3 count \(a.count)")
check(a.first == Y.Cue(start: 1200, duration: 2160, text: "All right, so here we are, in front of the elephants"), "srv3 first \(String(describing: a.first))")
check(a.count > 1 && a[1].text == "the cool thing", "srv3 words joined")
check(a.last?.text == "Tom & Jerry 'quoted' <b>", "srv3 entities \(a.last?.text ?? "")")

// classic: <text start dur>, entities escaped twice
let classic = #"<transcript><text start="0.5" dur="1.25">Xin ch&amp;#224;o</text><text start="3" dur="2">c&amp;amp;d</text><text start="4" dur="1"> </text></transcript>"#
let b = Y.parse(classic)
check(b.count == 2, "classic count \(b.count)")
check(b.first == Y.Cue(start: 500, duration: 1250, text: "Xin chào"), "classic first \(String(describing: b.first))")
check(b.last?.text == "c&d", "classic double escape \(b.last?.text ?? "")")
check(Y.parse("<html>not subtitles</html>").isEmpty, "nothing from other XML")

// Formats
check(Y.clock(0) == "00:00" && Y.clock(61_500) == "01:01" && Y.clock(3_725_000) == "1:02:05", "clock")
check(Y.clock(3_725_042, srt: true) == "01:02:05,042", "srt clock")
check(Y.timed(a) == "[00:00] All right, so here we are, in front of the elephants the cool thing\n\n[01:00] Tom & Jerry 'quoted' <b>", "timed: \(Y.timed(a))")
check(Y.plain(b) == "Xin chào c&d", "plain")
check(Y.srt(b) == "1\n00:00:00,500 --> 00:00:01,750\nXin chào\n\n2\n00:00:03,000 --> 00:00:05,000\nc&d\n", "srt: \(Y.srt(b))")
check(Y.srt([Y.Cue(start: 1000, duration: 0, text: "x")]).contains("00:00:01,000 --> 00:00:01,001"), "srt zero length")

// Track choice: asked, then Vietnamese, English, first; people over automatic
func t(_ c: String, _ auto: Bool = false) -> Y.Track { Y.Track(code: c, name: c, auto: auto, url: "") }
check(Y.choose([t("de"), t("en"), t("vi", true)], want: nil)?.code == "vi", "vi first")
check(Y.choose([t("en", true), t("en")], want: nil)?.auto == false, "people over automatic")
check(Y.choose([t("de"), t("en-GB")], want: nil)?.code == "en-GB", "en region")
check(Y.choose([t("de"), t("fr")], want: nil)?.code == "de", "first")
check(Y.choose([t("de", true), t("fr")], want: nil)?.code == "fr", "first made by people")
check(Y.choose([t("de"), t("en")], want: "de")?.code == "de", "asked")
check(Y.choose([t("de"), t("en")], want: "ja")?.code == "en", "asked but missing")
check(Y.choose([], want: nil) == nil, "none")

if failed > 0 { print("\(failed) YouTube test(s) failed"); exit(1) }
print("YouTube tests passed")
