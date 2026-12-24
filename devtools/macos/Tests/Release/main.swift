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
check(ReleaseFeed.isNewer("1.29.0.54", than: "1.29.0") && ReleaseFeed.isNewer("1.29.0.100", than: "1.29.0.54"), "a build between releases grows by its commits")
check(ReleaseFeed.isNewer("1.29.1", than: "1.29.0.54") && ReleaseFeed.isNewer("1.30.0", than: "1.29.0.54"), "the next release is newer than any build before it")
check(ReleaseFeed.latest(in: feed([release("v9.0.0"), release("now-board--v8.0.0"), release("devtools--v1.4.0")]))?.version == "1.4.0", "NOW's releases do not count")
check(ReleaseFeed.latest(in: feed([release("devtools--v1.9.0"), release("devtools--v1.10.0")]))?.version == "1.10.0", "the newest wins in any order")
check(ReleaseFeed.latest(in: feed([release("devtools--v2.0.0", zip: false), release("devtools--v2.1.0", draft: true), release("devtools--v2.2.0", pre: true)])) == nil, "no download, draft and prerelease are skipped")
check(ReleaseFeed.latest(in: Data("{\"message\":\"rate limit\"}".utf8)) == nil, "an error reply offers nothing")
let notes = "Text\n<!-- summary en: Updates from inside the app. -->\n<!-- summary vi: Cập nhật ngay trong app. -->\n## New"
check(ReleaseFeed.latest(in: feed([release("devtools--v1.4.0", body: notes)]))?.summary == ["en": "Updates from inside the app.", "vi": "Cập nhật ngay trong app."], "both summary lines are read")
check(ReleaseFeed.summary(in: "no comment here").isEmpty, "notes without a summary")
check(ReleaseFeed.summary(in: "<!-- summary en: \(String(repeating: "a", count: 500)) -->")["en"]?.count == 180, "a long line is cut")
print(failed == 0 ? "OK — \(passed) release checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
