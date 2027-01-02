import Foundation

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL \(what)") } }
func feed(_ items: [[String: Any]]) -> Data { try! JSONSerialization.data(withJSONObject: items) }
func release(_ tag: String, zip: Bool = true, draft: Bool = false, pre: Bool = false, body: Any = NSNull()) -> [String: Any] {
    ["tag_name": tag, "draft": draft, "prerelease": pre, "body": body, "assets": zip ? [["name": "Dev-Tools.zip"]] : []]
}

check(ReleaseFeed.isNewer("1.10.0", than: "1.9.0"), "1.10 is after 1.9")
check(!ReleaseFeed.isNewer("1.4.0", than: "1.4.0"), "the same version is not newer")
check(!ReleaseFeed.isNewer("1.3.0", than: "1.4.0"), "an older version is not newer")
check(ReleaseFeed.isNewer("1.29.55", than: "1.29.0") && ReleaseFeed.isNewer("1.29.100", than: "1.29.55"), "a build between releases grows by its commits")
check(ReleaseFeed.isNewer("1.30.0", than: "1.29.155"), "the next release is newer than any build before it")
check(ReleaseFeed.latest(in: feed([release("v9.0.0"), release("now-board--v8.0.0"), release("devtools--v1.4.0")]))?.version == "1.4.0", "NOW's releases do not count")
check(ReleaseFeed.latest(in: feed([release("devtools--v1.9.0"), release("devtools--v1.10.0")]))?.version == "1.10.0", "the newest wins in any order")
check(ReleaseFeed.latest(in: feed([release("devtools--v2.0.0", zip: false), release("devtools--v2.1.0", draft: true), release("devtools--v2.2.0", pre: true)])) == nil, "no download, draft and prerelease are skipped")
check(ReleaseFeed.latest(in: Data("{\"message\":\"rate limit\"}".utf8)) == nil, "an error reply offers nothing")
let notes = "Text\n<!-- summary en: Updates from inside the app. -->\n<!-- summary vi: Cập nhật ngay trong app. -->\n## New"
check(ReleaseFeed.latest(in: feed([release("devtools--v1.4.0", body: notes)]))?.summary == ["en": "Updates from inside the app.", "vi": "Cập nhật ngay trong app."], "both summary lines are read")
check(ReleaseFeed.summary(in: "no comment here").isEmpty, "notes without a summary")
check(ReleaseFeed.summary(in: "<!-- summary en: \(String(repeating: "a", count: 500)) -->")["en"]?.count == 180, "a long line is cut")

// What the button may say. "Newest" needs a list from GitHub, whatever else came back.
let good = feed([release("devtools--v1.4.0")])
func why(_ a: ReleaseFeed.Answer) -> String { if case .failed(let w, _) = a { w } else { "list" } }
check(why(ReleaseFeed.answer(good, status: 200)) == "list", "a list is an answer")
check(why(ReleaseFeed.answer(nil, status: 0)) == "network", "no answer at all")
check(ReleaseFeed.answer(Data(), status: 403, remaining: "0", reset: "1800000000") == .failed("limit", until: Date(timeIntervalSince1970: 1_800_000_000)), "too many questions, and until when")
check(why(ReleaseFeed.answer(Data(), status: 429)) == "limit" && why(ReleaseFeed.answer(Data(), status: 403, remaining: "12")) == "refused" && why(ReleaseFeed.answer(good, status: 502)) == "refused", "other refusals")
check(why(ReleaseFeed.answer(Data("<html>".utf8), status: 200)) == "unread" && why(ReleaseFeed.answer(feed([]), status: 200)) == "unread" && why(ReleaseFeed.answer(feed([release("v9.0.0")]), status: 200)) == "unread", "a broken or empty list is not \"newest\"")
let sized: [String: Any] = ["tag_name": "devtools--v1.4.0", "assets": [["name": "Dev-Tools-1.4.0.zip", "size": 1], ["name": "Dev-Buddy-1.4.0.zip.sha256", "size": 2], ["name": "Dev-Buddy-1.4.0.zip", "size": 3]]]
check(ReleaseFeed.latest(in: feed([sized]))?.size == 3, "the size is the one of the file that is downloaded")
check(ReleaseFeed.landed(on: "1.39.0", last: "1.38.0", checkedBefore: false) && ReleaseFeed.landed(on: "1.39.0", last: nil, checkedBefore: true), "updated, also from a copy that did not note its version")
check(!ReleaseFeed.landed(on: "1.39.0", last: "1.39.0", checkedBefore: true) && !ReleaseFeed.landed(on: "1.39.0", last: nil, checkedBefore: false) && !ReleaseFeed.landed(on: "1.38.0", last: "1.39.0", checkedBefore: true), "the same one, a first install and an older one say nothing")
check(ReleaseFeed.takenBack("1.39.0 open\n")?.why == "open" && ReleaseFeed.takenBack("") == nil, "the note of a version that was taken back")

// The website's feed, for when the list is refused.
let atom = Data(["v9.0.0", "devtools--v1.9.0", "devtools--v1.10.0", "devtools--v2.0.0-beta"].map { "<link rel=\"alternate\" href=\"https://github.com/a/b/releases/tag/\($0)\"/>" }.joined(separator: "\n").utf8)
check(ReleaseFeed.newest(ReleaseFeed.website(atom)) == .init(version: "1.10.0"), "the newest of the website's feed, without NOW's releases")
check(ReleaseFeed.website(Data("<html>sign in</html>".utf8)).isEmpty, "another page is not a feed")
check(ReleaseFeed.filled(.init(version: "1.4.0"), summary: ["en": "a"], size: 3) == .init(version: "1.4.0", summary: ["en": "a"], size: 3)
    && ReleaseFeed.filled(.init(version: "1.4.0", summary: ["en": "b"], size: 4), summary: ["en": "a"], size: 3).size == 4, "what was known stays, what is new wins")
print(failed == 0 ? "OK — \(passed) release checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
