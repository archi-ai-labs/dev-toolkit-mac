var NepCore = (function(exports) {
	Object.defineProperty(exports, Symbol.toStringTag, { value: "Module" });
	// \0rolldown/runtime.js
	var __defProp = Object.defineProperty;
	var __exportAll = (all, flags) => {
		let target = Object.setPrototypeOf({}, null);
		for (var name in all) __defProp(target, name, {
			get: all[name],
			enumerable: true
		});
		if (!(flags & 1)) __defProp(target, Symbol.toStringTag, { value: "Module" });
		return flags & 2 ? target : Object.preventExtensions(target);
	};
	// src/domain/records.ts
	/** True for a name every plain object already answers to. No stored id may be one. */
	var isInheritedName = (s) => s in Object.prototype;
	/** rec[id] when the record itself holds `id`, else undefined: '#/habit/constructor' finds no habit. */
	var own = (rec, id) => Object.hasOwn(rec, id) ? rec[id] : void 0;
	// src/domain/time.ts
	var DAY_MS = 864e5;
	var pad = (n, width = 2) => String(n).padStart(width, "0");
	/** A real calendar date: Date.UTC rolls '2026-02-30' over to March, so the key must round-trip. */
	var isDateKey = (s) => typeof s === "string" && /^\d{4}-\d{2}-\d{2}$/.test(s) && fromUtc(utcOf(s)) === s;
	/** Local calendar date of `d`. Never toISOString().slice(0, 10): that is UTC. */
	function toDateKey(d) {
		return `${pad(d.getFullYear(), 4)}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
	}
	function parseDateKey(k) {
		const [y = NaN, m = NaN, d = NaN] = k.split("-").map(Number);
		return {
			y,
			m,
			d
		};
	}
	function utcOf(k) {
		const { y, m, d } = parseDateKey(k);
		return Date.UTC(y, m - 1, d);
	}
	function fromUtc(ms) {
		const dt = new Date(ms);
		return `${pad(dt.getUTCFullYear(), 4)}-${pad(dt.getUTCMonth() + 1)}-${pad(dt.getUTCDate())}`;
	}
	function addDays(k, n) {
		return fromUtc(utcOf(k) + n * DAY_MS);
	}
	/** a − b in whole days. diffDays(today, yesterday) === 1. */
	function diffDays(a, b) {
		return Math.round((utcOf(a) - utcOf(b)) / DAY_MS);
	}
	function weekdayOf(k) {
		return new Date(utcOf(k)).getUTCDay();
	}
	/** Monday-first index: T2 = 0 … CN = 6. */
	var mondayIndex = (w) => (w + 6) % 7;
	/** Monday of the week holding `d` (weeks run T2 … CN, SPEC §14.2): addDays(d, −mondayIndex(weekdayOf(d))). */
	function weekStart(d) {
		return addDays(d, -mondayIndex(weekdayOf(d)));
	}
	function minutesOf(d) {
		return d.getHours() * 60 + d.getMinutes();
	}
	/** The logical day runs from dayStartMin to dayStartMin next day: 00:40 belongs to yesterday. */
	function logicalToday(now, dayStartMin) {
		const k = toDateKey(now);
		return minutesOf(now) < dayStartMin ? addDays(k, -1) : k;
	}
	/** The logical day of a stored instant, for data that has no ctx (the v2 -> v3 baseline run). The only
	*  place that turns an ISO time into a logical day, so the offset is a parameter, never the device's.
	*  local = UTC ms + tzOffsetMin minutes; the date of that local instant, minus one day when its minute
	*  of day < dayStartMin. undefined when Date.parse fails. */
	function logicalDateOf(iso, tzOffsetMin, dayStartMin) {
		const ms = Date.parse(iso);
		if (Number.isNaN(ms)) return void 0;
		const local = ms + tzOffsetMin * 6e4;
		const at = new Date(local);
		const minute = at.getUTCHours() * 60 + at.getUTCMinutes();
		const k = fromUtc(local);
		return minute < dayStartMin ? addDays(k, -1) : k;
	}
	/** Position of a time inside the logical day, so 23:30 sorts before 00:30. */
	function dayRel(min, dayStartMin) {
		return ((min - dayStartMin) % 1440 + 1440) % 1440;
	}
	function isLoggable(date, today, backfillDays) {
		const d = diffDays(today, date);
		return d >= 0 && d <= backfillDays;
	}
	/** A habit whose cue already passed today starts tomorrow. Unknown time -> today. */
	function startDateFor(anchorEndMin, nowMin, today, dayStartMin) {
		if (anchorEndMin === void 0) return today;
		return dayRel(anchorEndMin % 1440, dayStartMin) > dayRel(nowMin, dayStartMin) ? today : addDays(today, 1);
	}
	var maxDateKey = (a, b) => a >= b ? a : b;
	// src/domain/schedule.ts
	var ALL = [
		0,
		1,
		2,
		3,
		4,
		5,
		6
	];
	var WEEKDAYS$2 = [
		1,
		2,
		3,
		4,
		5
	];
	var WEEKENDS = [0, 6];
	var DAILY$1 = { kind: "daily" };
	function scheduleDays(s) {
		switch (s.kind) {
			case "daily": return new Set(ALL);
			case "weekdays": return new Set(WEEKDAYS$2);
			case "weekends": return new Set(WEEKENDS);
			case "custom": return new Set(s.days);
		}
	}
	var sameDays = (a, b) => a.length === b.length && a.every((d, i) => d === b[i]);
	/** Canonical form: all 7 -> daily; T2–T6 -> weekdays; T7+CN -> weekends; else custom. Empty -> null. */
	function normalizeSchedule(days) {
		const sorted = [...new Set(days)].sort((a, b) => a - b);
		if (sorted.length === 0) return null;
		if (sorted.length === 7) return { kind: "daily" };
		if (sameDays(sorted, WEEKDAYS$2)) return { kind: "weekdays" };
		if (sameDays(sorted, WEEKENDS)) return { kind: "weekends" };
		return {
			kind: "custom",
			days: sorted
		};
	}
	function sameSchedule(a, b) {
		return sameDays([...scheduleDays(a)].sort(), [...scheduleDays(b)].sort());
	}
	/** gap = habit days the anchor does not cover, ascending. */
	function covers(anchor, habit) {
		const a = scheduleDays(anchor);
		const gap = [...scheduleDays(habit)].filter((d) => !a.has(d)).sort((x, y) => x - y);
		return {
			ok: gap.length === 0,
			gap
		};
	}
	/** Effective-dated lookup: the last entry with from <= d; before the first, the first. */
	function lastFrom(list, d) {
		let found = list[0];
		for (const item of list) if (item.from <= d) found = item;
		return found;
	}
	function scheduleOn(h, d) {
		return lastFrom(h.schedules, d).value;
	}
	function currentLevel(h, d) {
		return lastFrom(h.levels, d);
	}
	function isPaused(h, d) {
		return h.pauses.some((p) => p.from <= d && (p.to === void 0 || d < p.to));
	}
	function isScheduled(h, d) {
		return d >= h.startDate && h.lifecycle !== "retired" && !isPaused(h, d) && scheduleDays(scheduleOn(h, d)).has(weekdayOf(d));
	}
	function entryScheduledOn(e, d) {
		return scheduleDays(e.schedule).has(weekdayOf(d));
	}
	// src/domain/scorecard.ts
	var WAKE_ORDER = 1e3;
	var SLEEP_ORDER = 1e6;
	var ORDER_STEP = 1e3;
	/** Non-archived entries ascending by order. */
	function sortedEntries(entries) {
		return Object.values(entries).filter((e) => !e.archivedAt).sort((a, b) => a.order - b.order || compareText$3(a.createdAt, b.createdAt) || compareText$3(a.id, b.id));
	}
	var compareText$3 = (a, b) => a < b ? -1 : a > b ? 1 : 0;
	function wakeEntry(entries) {
		return sortedEntries(entries).find((e) => e.role === "wake");
	}
	function sleepEntry(entries) {
		return sortedEntries(entries).find((e) => e.role === "sleep");
	}
	/** Midpoint of a and b; a undefined -> b − 1000; b undefined -> a + 1000. */
	function orderBetween(a, b) {
		if (a === void 0) return b === void 0 ? WAKE_ORDER : b - ORDER_STEP;
		if (b === void 0) return a + ORDER_STEP;
		return (a + b) / 2;
	}
	/** Writes order = 1000 * (i + 1) along `seq`, copying only entries whose order changes. */
	function withSequence(entries, seq) {
		const out = { ...entries };
		seq.forEach((e, i) => {
			const order = ORDER_STEP * (i + 1);
			if (e.order !== order) out[e.id] = {
				...e,
				order
			};
		});
		return out;
	}
	/** Reassign order = 1000 * (i + 1) to non-archived entries in current sequence (archived keep theirs). */
	function rebalance(entries) {
		return withSequence(entries, sortedEntries(entries));
	}
	/** Order for a slot between two neighbours, or undefined when the gap is too small (< 1 either side). */
	function slotOrder(prev, next) {
		if (prev && next && next.order - prev.order < 2) return void 0;
		return orderBetween(prev?.order, next?.order);
	}
	/** Order value for a new entry right after `afterId` (default: after the last non-sleep entry),
	*  always before the sleep bookend. Rebalances first when the gap would drop below 1. */
	function insertAfter(entries, afterId) {
		const place = (es) => {
			const seq = sortedEntries(es);
			const sleepIdx = seq.findIndex((e) => e.role === "sleep");
			const lastBeforeSleep = (sleepIdx === -1 ? seq.length : sleepIdx) - 1;
			const found = afterId === void 0 ? -1 : seq.findIndex((e) => e.id === afterId);
			const idx = found === -1 || sleepIdx !== -1 && found >= sleepIdx ? lastBeforeSleep : found;
			return {
				order: slotOrder(seq[idx], seq[idx + 1]),
				entries: es
			};
		};
		const first = place(entries);
		if (first.order !== void 0) return {
			order: first.order,
			entries
		};
		const balanced = place(rebalance(entries));
		return {
			order: balanced.order ?? orderBetween(void 0, void 0),
			entries: balanced.entries
		};
	}
	var isTimed = (e) => e.timeMin !== void 0;
	/** Whether a slot in `rest` (between rest[s-1] and rest[s]) agrees with time `t`. Bookends are not
	*  compared: nothing can be placed before wake or after sleep anyway. */
	function slotFits(rest, s, t, dayStartMin) {
		const above = rest.slice(0, s).reverse().find((e) => isTimed(e) && e.role !== "wake");
		const below = rest.slice(s).find((e) => isTimed(e) && e.role !== "sleep");
		return (above?.timeMin === void 0 || dayRel(above.timeMin, dayStartMin) <= t) && (below?.timeMin === void 0 || dayRel(below.timeMin, dayStartMin) >= t);
	}
	/** Move the timed entry `id` between its timed neighbours by dayRel. Untimed entries keep
	*  their relative order. Bookends never move. Returns updated entries.
	*  The entry moves as little as possible: to the nearest slot whose timed neighbours agree with
	*  its time. When leftover inversions leave no such slot, it goes before the first later entry. */
	function placeByTime(entries, id, dayStartMin) {
		const target = entries[id];
		if (!target || target.archivedAt || target.role || target.timeMin === void 0) return entries;
		const t = dayRel(target.timeMin, dayStartMin);
		const seq = sortedEntries(entries);
		const current = seq.findIndex((e) => e.id === id);
		const rest = seq.filter((e) => e.id !== id);
		const wakeIdx = rest.findIndex((e) => e.role === "wake");
		const sleepIdx = rest.findIndex((e) => e.role === "sleep");
		const lo = wakeIdx + 1;
		const hi = sleepIdx === -1 ? rest.length : sleepIdx;
		if (current >= lo && current <= hi && slotFits(rest, current, t, dayStartMin)) return entries;
		let slot;
		for (let d = 0; d <= rest.length && slot === void 0; d++) for (const s of [current - d, current + d]) if (s >= lo && s <= hi && slotFits(rest, s, t, dayStartMin)) {
			slot = s;
			break;
		}
		if (slot === void 0) {
			const later = rest.findIndex((e, i) => i >= lo && i < hi && isTimed(e) && dayRel(e.timeMin, dayStartMin) > t);
			slot = later === -1 ? hi : later;
		}
		const order = slotOrder(rest[slot - 1], rest[slot]);
		if (order !== void 0) return {
			...entries,
			[id]: {
				...target,
				order
			}
		};
		return withSequence(entries, [
			...rest.slice(0, slot),
			target,
			...rest.slice(slot)
		]);
	}
	/** Vertical gap in px between two timed rows: min(40, round(4 * sqrt(max(0, deltaMin)))). */
	function gapPx(deltaMin) {
		return Math.min(40, Math.round(4 * Math.sqrt(Math.max(0, deltaMin))));
	}
	// src/domain/text.ts
	/** NFC, trim, collapse inner whitespace, lowercase. */
	function normalizeVi(s) {
		return s.normalize("NFC").trim().replace(/\s+/gu, " ").toLowerCase();
	}
	/** normalizeVi, then NFD, strip combining marks (\p{M}), đ -> d. "Thỏa" -> "thoa". */
	function foldVi(s) {
		return normalizeVi(s).normalize("NFD").replace(/\p{M}/gu, "").replace(/đ/gu, "d");
	}
	/** Same text after normalizeVi. Empty/undefined never equal. Locations compare with samePlace. */
	function sameText(a, b) {
		if (a === void 0 || b === void 0) return false;
		const na = normalizeVi(a);
		return na !== "" && na === normalizeVi(b);
	}
	var TRAILING_MARKS = /(?<![.!?…;,:])[.!?…;,:]+$/u;
	/** The place a location names, for comparing two locations: normalizeVi, then trailing punctuation
	*  and a leading "ở"/"tại" the user typed are dropped ("Ở nhà." -> "nhà"). Copy splices locations the
	*  same way (copy/sentences.ts placePhrase). */
	function placeKey(s) {
		return normalizeVi(s).replace(TRAILING_MARKS, "").trim().replace(/^(?:ở|tại)(?:\s+|$)/u, "");
	}
	/** Same place: "ở nhà" and "nhà" are one place, so neither the "cùng chỗ" score nor the
	*  "Thói quen ở …, còn việc gắn vào ở …" issue tells them apart. Empty/undefined never equal. */
	function samePlace(a, b) {
		if (a === void 0 || b === void 0) return false;
		const ka = placeKey(a);
		return ka !== "" && ka === placeKey(b);
	}
	var WORDCHAR = String.raw`\p{L}\p{N}`;
	var START = `(?<![${WORDCHAR}])`;
	var END = `(?![${WORDCHAR}])`;
	var NUM = String.raw`\d+(?:[.,]\d+)?`;
	function viText(s) {
		const norm = normalizeVi(s);
		const fold = foldVi(norm);
		return {
			norm,
			fold,
			accented: norm !== fold
		};
	}
	var escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
	/** Alternation source for whole phrases; a space in a phrase matches any whitespace run. */
	function alternation(phrases) {
		return [...phrases].sort((a, b) => b.length - a.length).map((p) => p.split(" ").map(escapeRe).join(String.raw`\s+`)).join("|");
	}
	/** Builds the pattern twice, once with accented and once with folded keywords, and picks one
	*  per input by the accent rule above. `build` receives the alternation of the keywords. */
	function accentAware(phrases, build) {
		const exact = new RegExp(build(alternation(phrases.map(normalizeVi))), "u");
		const folded = new RegExp(build(alternation(phrases.map(foldVi))), "u");
		return (t) => t.accented ? exact.test(t.norm) : folded.test(t.fold);
	}
	/** Whole-word keyword set under the accent rule. Phrases are written with their diacritics. */
	function keywordSet(phrases) {
		return accentAware(phrases, (alt) => `${START}(?:${alt})${END}`);
	}
	/** Whole-word keyword predicate under the accent rule at the top of this file: input typed with
	*  diacritics must match a phrase's own diacritics ("Gõ phím" is not "phim"), input typed entirely
	*  without them matches the folded phrase ("nhau bia" is "nhậu"). Accents are judged on the whole
	*  input. With `at: 'start'` the phrase must open the text (leading punctuation aside), so a first-word
	*  test keeps the accent rule of the whole line. */
	function keywords(phrases, opts = {}) {
		const test = opts.at === "start" ? accentAware(phrases, (alt) => `^[^${WORDCHAR}]*(?:${alt})${END}`) : keywordSet(phrases);
		return (text) => test(viText(text));
	}
	/** Whole-word phrases matched on the folded text whatever the input's accents. */
	function loose(phrases, flags = "u") {
		return new RegExp(`${START}(?:${alternation(phrases.map(foldVi))})${END}`, flags);
	}
	new RegExp(`^(?:${alternation([
		"Netflix",
		"YouTube",
		"TikTok",
		"Facebook",
		"Messenger",
		"Instagram",
		"Reels",
		"Threads",
		"Zalo",
		"Telegram",
		"Viber",
		"Google",
		"Gmail",
		"Outlook",
		"Excel",
		"Word",
		"PowerPoint",
		"Teams",
		"Zoom",
		"Slack",
		"Notion",
		"Discord",
		"Twitter",
		"Reddit",
		"Pinterest",
		"Spotify",
		"Duolingo",
		"Kindle",
		"Shopee",
		"Lazada",
		"Tiki",
		"Grab",
		"Strava",
		"Garmin",
		"Apple",
		"Samsung",
		"Chrome",
		"Coursera",
		"Udemy",
		"Starbucks",
		"Highlands",
		"Phúc Long",
		"Circle K",
		"Việt Nam",
		"Hà Nội",
		"Sài Gòn",
		"Hồ Chí Minh",
		"Đà Nẵng",
		"Đà Lạt",
		"Huế",
		"Hải Phòng",
		"Cần Thơ",
		"Nha Trang",
		"Vũng Tàu",
		"Hạ Long",
		"Phú Quốc",
		"Hồ Tây",
		"Hồ Gươm"
	].map(normalizeVi))})${END}`, "iu");
	var VAGUE_PHRASES = [
		"buổi sáng",
		"buổi trưa",
		"buổi chiều",
		"buổi tối",
		"giờ nghỉ trưa",
		"giờ làm việc",
		"giờ làm",
		"sau giờ làm",
		"sau giờ làm việc",
		"khi rảnh",
		"lúc rảnh",
		"khi rảnh rỗi",
		"lúc rảnh rỗi",
		"lúc nào đó",
		"cuối ngày",
		"đầu ngày"
	];
	loose(VAGUE_PHRASES);
	loose(VAGUE_PHRASES, "gu");
	new Set([
		"vào",
		"trong",
		"lúc",
		"khi",
		"tầm",
		"khoảng",
		"cả",
		"mỗi",
		"một",
		"những",
		"các",
		"thời",
		"gian",
		"của",
		"tôi",
		"mình",
		"là",
		"thường",
		"sau",
		"trước",
		"sớm",
		"muộn",
		"hôm",
		"nay",
		"đó",
		"nào",
		"ngày"
	].map(foldVi));
	new RegExp(`${NUM}\\s*(?:(?:kg|km|trieu|tr)${END}|%)|\\$\\s*\\d|\\d\\s*\\$`, "u");
	accentAware([
		"cân",
		"đồng",
		"đ"
	], (alt) => `${NUM}\\s*(?:${alt})${END}`);
	new RegExp(`${START}(?:truoc\\s+ngay|truoc\\s+tet|cuoi\\s+nam|cuoi\\s+thang|trong\\s+vong(?!\\s*${NUM}\\s*(?:phut|ph|p|giay)${END}))${END}`, "u");
	accentAware([
		"giảm",
		"đạt",
		"kiếm",
		"tăng"
	], (alt) => `${START}(?:${alt})${END}(?:\\s+\\p{L}+){0,2}\\s*\\d`);
	keywordSet(["giảm cân"]);
	new RegExp(`(?<![${WORDCHAR}.,])(${NUM})\\s*(?:phut|ph|p|')(?![${WORDCHAR}])`, "gu");
	new RegExp(`(?<![${WORDCHAR}.,])(${NUM})\\s*giay${END}`, "gu");
	new RegExp(`(?<!luc\\s+)${START}(?:${NUM}|mot|hai|ba|nua)\\s*(?:(?:gio|h)(?:\\s*\\d{1,2})?|tieng(?!\\s+(?:anh|viet|nhat|trung|han|phap|duc|nga)${END}))${END}`, "u");
	new RegExp(`${START}(?:ba|bon|nam|sau|bay|tam|chin|muoi)(?:\\s+\\p{L}+)?\\s+phut${END}`, "u");
	new RegExp(`${START}(?:[2-9]|\\d{2,})\\s*trang${END}`, "u");
	[
		{
			anchor: [
				"cà phê",
				"pha trà",
				"uống trà"
			],
			behavior: [
				"đọc",
				"viết",
				"nhật ký",
				"kế hoạch",
				"thiền"
			]
		},
		{
			anchor: ["đánh răng"],
			behavior: [
				"chỉ nha khoa",
				"súc miệng",
				"rửa mặt",
				"dưỡng da"
			]
		},
		{
			anchor: [
				"về nhà",
				"về đến nhà",
				"về tới nhà"
			],
			behavior: [
				"thay đồ",
				"thay quần áo",
				"tập thể dục",
				"tập luyện",
				"tập gym",
				"tập yoga",
				"yoga",
				"giãn cơ",
				"đi bộ"
			]
		},
		{
			anchor: [
				"thức dậy",
				"tỉnh dậy",
				"báo thức"
			],
			behavior: [
				"uống nước",
				"cốc nước",
				"dọn giường",
				"giãn cơ",
				"hít thở",
				"thiền"
			]
		},
		{
			anchor: [
				"ăn sáng",
				"ăn trưa",
				"ăn tối"
			],
			behavior: [
				"vitamin",
				"uống thuốc",
				"rửa bát",
				"đi bộ",
				"dọn bàn"
			]
		},
		{
			anchor: [
				"lên giường",
				"đi ngủ",
				"sạc điện thoại"
			],
			behavior: [
				"đọc",
				"nhật ký",
				"biết ơn",
				"thiền",
				"hít thở"
			]
		},
		{
			anchor: [
				"mở laptop",
				"mở máy",
				"bật máy",
				"ngồi vào bàn"
			],
			behavior: [
				"kế hoạch",
				"việc quan trọng",
				"danh sách",
				"viết",
				"code",
				"lập trình"
			]
		},
		{
			anchor: [
				"gập laptop",
				"tắt máy",
				"hết giờ làm"
			],
			behavior: [
				"ghi lại",
				"nhật ký",
				"kế hoạch",
				"dọn bàn"
			]
		},
		{
			anchor: ["tắm"],
			behavior: [
				"giãn cơ",
				"dưỡng da",
				"thiền"
			]
		},
		{
			anchor: ["rửa bát"],
			behavior: ["dọn", "lau"]
		},
		{
			anchor: [
				"chạy xe",
				"đi làm",
				"ra khỏi nhà",
				"lên xe"
			],
			behavior: ["nghe", "podcast"]
		},
		{
			anchor: ["họp"],
			behavior: ["ghi chú", "ghi lại"]
		}
	].map((p) => ({
		anchor: keywordSet(p.anchor),
		behavior: keywordSet(p.behavior)
	}));
	var SCREEN = [
		"điện thoại",
		"lướt",
		"mạng xã hội",
		"facebook",
		"tiktok",
		"youtube",
		"game"
	];
	[
		{
			identity: [
				"sức khỏe",
				"sức khoẻ",
				"khỏe",
				"khoẻ",
				"lành mạnh",
				"giảm cân",
				"cân nặng",
				"vóc dáng",
				"vận động",
				"thể thao",
				"thể dục",
				"chạy bộ",
				"tập gym",
				"ăn uống",
				"ăn sạch",
				"eat clean"
			],
			reward: [
				"trà sữa",
				"bánh ngọt",
				"đồ ngọt",
				"bánh kẹo",
				"kẹo",
				"kem",
				"nước ngọt",
				"coca",
				"pepsi",
				"đồ chiên",
				"gà rán",
				"khoai tây chiên",
				"snack",
				"bim bim",
				"ăn vặt",
				"pizza",
				"fast food",
				"mì tôm",
				"socola",
				"sô cô la",
				"chocolate",
				"bia",
				"rượu",
				"thuốc lá"
			]
		},
		{
			identity: ["ngủ", "dậy sớm"],
			reward: [
				...SCREEN,
				"cà phê",
				"trà sữa",
				"netflix",
				"phim"
			]
		},
		{
			identity: ["tập trung", "làm việc sâu"],
			reward: SCREEN
		},
		{
			identity: ["gia đình"],
			reward: SCREEN
		},
		{
			identity: [
				"tiết kiệm",
				"chi tiêu",
				"tài chính"
			],
			reward: [
				"mua sắm",
				"mua",
				"shopee",
				"lazada",
				"tiki",
				"đặt đồ ăn",
				"order",
				"trà sữa"
			]
		},
		{
			identity: ["thuốc lá", "hút thuốc"],
			reward: [
				"thuốc lá",
				"hút thuốc",
				"vape"
			]
		},
		{
			identity: [
				"rượu",
				"bia",
				"nhậu",
				"tỉnh táo"
			],
			reward: [
				"rượu",
				"bia",
				"nhậu"
			]
		}
	].map((c) => ({
		identity: keywordSet(c.identity),
		reward: keywordSet(c.reward)
	}));
	[
		{
			verbs: ["đọc"],
			suggestion: "Mở sách, đọc 1 trang"
		},
		{
			verbs: ["chạy"],
			suggestion: "Mang giày chạy, ra tới cửa"
		},
		{
			verbs: ["viết"],
			suggestion: "Viết 1 câu"
		},
		{
			verbs: ["code", "lập trình"],
			suggestion: "Mở editor, viết 1 dòng"
		},
		{
			verbs: ["học tiếng anh"],
			suggestion: "Mở app, học 1 từ"
		},
		{
			verbs: ["học"],
			suggestion: "Mở tài liệu ra"
		},
		{
			verbs: ["thiền"],
			suggestion: "Ngồi yên, hít thở 3 lần"
		},
		{
			verbs: ["tập", "giãn cơ"],
			unless: ["tập trung"],
			suggestion: "Trải thảm, làm 1 động tác"
		},
		{
			verbs: ["dọn"],
			suggestion: "Dọn 1 món đồ"
		},
		{
			verbs: ["uống nước"],
			suggestion: "Rót 1 cốc nước"
		}
	].map((r) => ({
		verbs: keywordSet(r.verbs),
		unless: r.unless ? keywordSet(r.unless) : void 0,
		suggestion: r.suggestion
	}));
	/** Each phrase in its accented and its typed-without-diacritics spelling. */
	var bothSpellings = (phrases) => [...new Set(phrases.flatMap((p) => [normalizeVi(p), foldVi(p)]))];
	var UNITS = bothSpellings([
		"phút",
		"ph",
		"p",
		"giây",
		"giờ",
		"tiếng",
		"h",
		"lần",
		"trang",
		"km",
		"m",
		"lít",
		"ml",
		"cái",
		"bài",
		"chữ",
		"từ",
		"câu",
		"dòng",
		"bước",
		"vòng",
		"hiệp",
		"cốc",
		"ly",
		"quyển",
		"cuốn",
		"chương",
		"động tác"
	]);
	var FREQUENCIES = bothSpellings([
		"mỗi ngày",
		"hằng ngày",
		"hàng ngày",
		"mỗi sáng",
		"mỗi tối",
		"mỗi tuần"
	]);
	new RegExp(`${START}${NUM}\\s*(?:(?:${alternation(UNITS)})${END})?`, "giu");
	new RegExp(`${START}(?:${alternation(FREQUENCIES)})${END}`, "giu");
	var compareText$2 = (a, b) => a < b ? -1 : a > b ? 1 : 0;
	/** Newest createdAt first; id breaks a tie so the pick is stable. */
	var newestFirst = (a, b) => compareText$2(b.createdAt, a.createdAt) || compareText$2(b.id, a.id);
	function isLive(p) {
		return p.status === "active";
	}
	function plansOn(data, entryId) {
		return Object.values(data.breakPlans).filter((p) => p.entryId === entryId).sort(newestFirst);
	}
	/** Live plan on entryId (newest createdAt if repair missed a duplicate). */
	function livePlanFor(data, entryId) {
		return plansOn(data, entryId).find(isLive);
	}
	/** livePlanFor for every entry at once, in one pass over the plans: asking livePlanFor for each row of
	*  the day rescans every plan per row. Entries without a live plan are absent. */
	function livePlansByEntry(data) {
		const out = /* @__PURE__ */ new Map();
		for (const p of Object.values(data.breakPlans)) {
			if (!isLive(p)) continue;
			const kept = out.get(p.entryId);
			if (!kept || newestFirst(p, kept) < 0) out.set(p.entryId, p);
		}
		return out;
	}
	/** notFound: unknown or archived; bookend: role set; hasPlan: livePlanFor exists; notMinus: rating !== '-'.
	*  hasPlan is checked before the rating, so an entry re-rated while its plan runs still leads to that plan. */
	function canStartPlan(data, entryId) {
		const e = own(data.entries, entryId);
		if (!e || e.archivedAt) return {
			ok: false,
			reason: "notFound"
		};
		if (e.role) return {
			ok: false,
			reason: "bookend"
		};
		const live = livePlanFor(data, entryId);
		if (live) return {
			ok: false,
			reason: "hasPlan",
			planId: live.id
		};
		if (e.rating !== "-") return {
			ok: false,
			reason: "notMinus"
		};
		return { ok: true };
	}
	var isAvoided = (ev) => ev.type === "avoided";
	function avoidedTotal(plan) {
		return plan.events.filter(isAvoided).length;
	}
	function avoidedOn(plan, date) {
		return plan.events.filter((ev) => isAvoided(ev) && ev.date === date).length;
	}
	/** Avoided events with date in (today − windowDays, today], chronological by (date, at); key `${plan.id}|${at}`.
	*  A repeated timestamp (two events in one millisecond, or an imported copy) gets a `|n` suffix so keys
	*  stay unique. */
	function avoidStrokes(plan, today, windowDays) {
		const from = addDays(today, -windowDays);
		const seen = /* @__PURE__ */ new Map();
		return plan.events.filter((ev) => isAvoided(ev) && ev.date > from && ev.date <= today).sort((a, b) => compareText$2(a.date, b.date) || compareText$2(a.at, b.at)).map((ev) => {
			const base = `${plan.id}|${ev.at}`;
			const n = seen.get(base) ?? 0;
			seen.set(base, n + 1);
			return {
				key: n === 0 ? base : `${base}|${n}`,
				date: ev.date
			};
		});
	}
	/** Newest slip date <= today. */
	function latestSlip(plan, today) {
		let latest;
		for (const ev of plan.events) if (ev.type === "slip" && ev.date <= today && (latest === void 0 || ev.date > latest)) latest = ev.date;
		return latest;
	}
	/** entryScheduledOn with the entry's weekdays read once, for walks that ask about many days. undefined
	*  counts every day as scheduled. */
	function scheduledOn$1(entry) {
		if (entry === void 0) return () => true;
		const days = scheduleDays(entry.schedule);
		return (d) => days.has(weekdayOf(d));
	}
	/** The plan's events by day, in one pass, for walks that look days up: the first slip of each day (the
	*  one slipOn finds) and whether the day has an avoidance. */
	function eventsByDay(plan) {
		const days = /* @__PURE__ */ new Map();
		for (const ev of plan.events) {
			let day = days.get(ev.date);
			if (!day) days.set(ev.date, day = { avoided: false });
			if (ev.type === "slip") day.slip ??= ev;
			else if (isAvoided(ev)) day.avoided = true;
		}
		return days;
	}
	/** The slips counted by slipRun, newest first. */
	function runSlips(plan, entry, today) {
		const last = latestSlip(plan, today);
		if (last === void 0) return [];
		const days = eventsByDay(plan);
		const scheduled = scheduledOn$1(entry);
		const out = [];
		for (let i = 0; i < 14; i++) {
			const d = addDays(last, -i);
			const day = days.get(d);
			if (day?.slip) out.push(day.slip);
			else if (scheduled(d) || day) break;
		}
		return out;
	}
	/** SPEC §13.6: walk back from latestSlip at most SLIP_WALK_DAYS days; slip -> +1; a day without a slip
	*  that is scheduled or has any event -> stop; a quiet unscheduled day -> skip. entry undefined counts
	*  every day as scheduled. A scheduled day between two slips breaks the run whatever it holds: the app
	*  does not guess. An avoidance logged on an unscheduled day breaks it too, the same day rule as
	*  planRecoveries, so the check never says "both missed" while the pile counts a recovery. */
	function slipRun(plan, entry, today) {
		return runSlips(plan, entry, today).length;
	}
	/** isLive && slipRun >= 2 && diffDays(today, latestSlip) <= SLIP_CHECK_FRESH_DAYS && not acked since latestSlip. */
	function slipCheckDue(plan, entry, today) {
		if (!isLive(plan)) return false;
		const last = latestSlip(plan, today);
		if (last === void 0 || diffDays(today, last) > 7) return false;
		if (plan.slipCheckAckOn !== void 0 && plan.slipCheckAckOn >= last) return false;
		return slipRun(plan, entry, today) >= 2;
	}
	/** isLive && reviewOn !== undefined && today >= reviewOn. */
	function reviewDue(plan, today) {
		return isLive(plan) && plan.reviewOn !== void 0 && today >= plan.reviewOn;
	}
	/** Tasks without doneAt: invisible order, then difficult order. */
	function pendingTasks(plan) {
		return [...plan.invisible.filter((t) => !t.doneAt).map((task) => ({
			lever: "hide",
			task
		})), ...plan.difficult.filter((t) => !t.doneAt).map((task) => ({
			lever: "block",
			task
		}))];
	}
	/** ended -> null; slipCheckDue -> check; else first pending task -> task; else reviewDue -> review; else null. */
	function planLine(plan, entry, today) {
		if (!isLive(plan)) return null;
		if (slipCheckDue(plan, entry, today)) return { kind: "check" };
		const first = pendingTasks(plan)[0];
		if (first) return {
			kind: "task",
			lever: first.lever,
			task: first.task
		};
		if (reviewDue(plan, today)) return { kind: "review" };
		return null;
	}
	/** Row data for buildTimeline. */
	function planRow(data, plan, today) {
		const strokes = avoidStrokes(plan, today, 28);
		return {
			planId: plan.id,
			total: avoidedTotal(plan),
			today: avoidedOn(plan, today),
			recent: strokes.length,
			strokes,
			line: planLine(plan, data.entries[plan.entryId], today)
		};
	}
	var hasText = (s) => (s?.trim() ?? "") !== "";
	/** Law order; hide/block by non-empty lists, attract/contract by any text. */
	function usedLevers(plan) {
		const used = [];
		if (plan.invisible.length > 0) used.push("hide");
		if (hasText(plan.unattractive?.reframe) || hasText(plan.unattractive?.pointAndCall)) used.push("attract");
		if (plan.difficult.length > 0) used.push("block");
		if (hasText(plan.unsatisfying?.partner) || hasText(plan.unsatisfying?.consequence)) used.push("contract");
		return used;
	}
	[
		["phone", [
			"điện thoại",
			"lướt",
			"mạng xã hội",
			"facebook",
			"tiktok",
			"zalo",
			"instagram",
			"reels"
		]],
		["video", [
			"youtube",
			"phim",
			"netflix",
			"tivi",
			"tv"
		]],
		["game", ["game", "chơi game"]],
		["sweets", [
			"đồ ngọt",
			"bánh ngọt",
			"kẹo",
			"snack",
			"ăn vặt",
			"trà sữa"
		]],
		["smoking", ["thuốc lá", "hút thuốc"]],
		["drinking", [
			"bia",
			"rượu",
			"nhậu"
		]],
		["shopping", [
			"mua sắm",
			"shopee",
			"lazada",
			"mua online",
			"săn sale"
		]]
	].map(([topic, phrases]) => ({
		topic,
		test: keywords(phrases)
	}));
	keywords([
		"mỗi lần",
		"mỗi khi",
		"sau mỗi",
		"trước mỗi",
		"mỗi ngày",
		"mỗi tối",
		"mỗi sáng"
	]);
	keywords([
		"không",
		"tránh",
		"chỉ"
	], { at: "start" });
	// src/domain/errors.ts
	var DomainError = class extends Error {
		code;
		detail;
		constructor(code, detail) {
			super(code);
			this.name = "DomainError";
			this.code = code;
			this.detail = detail;
		}
	};
	var isDomainError = (e, code) => e instanceof DomainError && (code === void 0 || e.code === code);
	// src/domain/textLimit.ts
	/** The longest free text the app stores, in code points. */
	var MAX_TEXT = 2e4;
	/** `s` cut to its first `max` code points, so a surrogate pair is never split; `s` itself when it fits.
	*  The same cut as Array.from(s).slice(0, max).join(''), but it reads at most `max` code points of a
	*  string that may be megabytes long. A lone surrogate counts as one, as the string iterator does. */
	function clampText(s, max = MAX_TEXT) {
		if (s.length <= max) return s;
		let end = 0;
		for (let n = 0; n < max && end < s.length; n++) end += (s.codePointAt(end) ?? 0) > 65535 ? 2 : 1;
		return end === s.length ? s : s.slice(0, end);
	}
	/** A typed text as a command stores it: trimmed, at most MAX_TEXT code points, and trimmed again at
	*  the cut, the way reviewNote stores a review note. Empty when nothing but space was typed. */
	var storedText = (s) => clampText(s.trim()).trimEnd();
	// src/domain/breakCommands.ts
	var breakCommands_exports = /* @__PURE__ */ __exportAll({
		ackSlipCheck: () => ackSlipCheck,
		addPlanTask: () => addPlanTask,
		clearSlip: () => clearSlip,
		completePlanTask: () => completePlanTask,
		createBreakPlan: () => createBreakPlan,
		endBreakPlan: () => endBreakPlan,
		endedPlan: () => endedPlan,
		logAvoided: () => logAvoided,
		logSlip: () => logSlip,
		recordPlanReview: () => recordPlanReview,
		removePlanTask: () => removePlanTask,
		slipCheckAcked: () => slipCheckAcked,
		snoozePlanReview: () => snoozePlanReview,
		uncompletePlanTask: () => uncompletePlanTask,
		unlogAvoided: () => unlogAvoided,
		updateBreakPlan: () => updateBreakPlan
	});
	var FEELINGS$1 = [
		"tired",
		"bored",
		"stressed",
		"anxious",
		"lonely",
		"neutral"
	];
	var NEEDS$1 = [
		"stress",
		"rest",
		"entertainment",
		"connection",
		"avoidance",
		"other"
	];
	var LEVERS$1 = [
		"hide",
		"attract",
		"block",
		"contract"
	];
	var CUE_ANSWERS = [
		"present",
		"less",
		"gone"
	];
	var STATEMENT_KINDS = ["iAm", "iAmNot"];
	var invalid$2 = (detail) => new DomainError("INVALID_INPUT", detail);
	function planOf(data, planId) {
		const p = data.breakPlans[planId];
		if (!p) throw new DomainError("NOT_FOUND", { planId });
		return p;
	}
	function activePlan(data, planId) {
		const p = planOf(data, planId);
		if (p.status !== "active") throw new DomainError("PLAN_NOT_ACTIVE", { planId });
		return p;
	}
	var putPlans$1 = (data, plans) => ({
		...data,
		breakPlans: {
			...data.breakPlans,
			...Object.fromEntries(plans.map((p) => [p.id, p]))
		}
	});
	/** The plan as ended at `now`: status ended, endedAt set, reviewOn removed. Used by endBreakPlan and by
	*  archiveEntry, which ends the entry's live plan in the same command. */
	function endedPlan(plan, now) {
		const next = {
			...plan,
			status: "ended",
			endedAt: now,
			updatedAt: now
		};
		delete next.reviewOn;
		return next;
	}
	/** The plan with its two-slips check acked: slipCheckAckOn = the latest slip, not the calendar day, so a
	*  slip logged after the ack (even later the same day) brings the check back. Unchanged without a slip.
	*  Used by ackSlipCheck and by createHabitFromDraft, where linking the replacement the check offers
	*  answers it. */
	function slipCheckAcked(plan, today) {
		const last = latestSlip(plan, today);
		return last === void 0 ? plan : {
			...plan,
			slipCheckAckOn: last
		};
	}
	/** Writes `next` (stamped updatedAt = now), or returns `data` itself when it equals `plan`, so a no-op
	*  records no revision. */
	function commit(data, plan, next, now) {
		return samePlan(plan, next) ? data : putPlans$1(data, [{
			...next,
			updatedAt: now
		}]);
	}
	/** Deep equality over JSON-like values; keys holding undefined count as absent. */
	function sameValue(a, b) {
		if (a === b) return true;
		if (typeof a !== "object" || typeof b !== "object" || a === null || b === null) return false;
		if (Array.isArray(a) !== Array.isArray(b)) return false;
		const ra = a;
		const rb = b;
		const ka = Object.keys(ra).filter((k) => ra[k] !== void 0);
		const kb = Object.keys(rb).filter((k) => rb[k] !== void 0);
		return ka.length === kb.length && ka.every((k) => sameValue(ra[k], rb[k]));
	}
	var samePlan = (a, b) => sameValue({
		...a,
		updatedAt: ""
	}, {
		...b,
		updatedAt: ""
	});
	/** Text as stored (storedText: trimmed, at most MAX_TEXT code points), or undefined for an empty one
	*  (which clears an optional field). Every plan text goes through here, task texts included. */
	function optText(v, field) {
		if (v === void 0) return void 0;
		if (typeof v !== "string") throw invalid$2({ field });
		return storedText(v) || void 0;
	}
	function requireFeelings(v) {
		if (!Array.isArray(v) || !v.every((f) => FEELINGS$1.includes(f))) throw invalid$2({ feelings: v });
		return [...new Set(v)];
	}
	function requireNeed(v) {
		if (!NEEDS$1.includes(v)) throw invalid$2({ need: v });
		return v;
	}
	function requireIdentity(data, identityId) {
		const i = data.identities[identityId];
		if (!i || i.archivedAt) throw invalid$2({
			identityId,
			reason: i ? "archived" : "unknown"
		});
		return i.id;
	}
	/** Day order, the same tie-breaks as sortedEntries. */
	var entryBefore = (a, b) => a.order - b.order || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
	/** The cue entry must be active and earlier in the day than the plan's entry. */
	function requireCueEntry(data, entryId, cueId) {
		const cue = data.entries[cueId];
		const entry = data.entries[entryId];
		if (!cue || cue.archivedAt) throw invalid$2({
			precedingEntryId: cueId,
			reason: cue ? "archived" : "unknown"
		});
		if (!entry || cue.id === entry.id || entryBefore(cue, entry) >= 0) throw invalid$2({
			precedingEntryId: cueId,
			reason: "notEarlier"
		});
		return cue.id;
	}
	function buildStatement(kind, text) {
		if (!STATEMENT_KINDS.includes(kind)) throw invalid$2({ statementKind: kind });
		const t = optText(text, "statementText");
		return t ? {
			kind,
			text: t
		} : void 0;
	}
	/** Merges a patch of optional texts into `prev`: a key present with undefined or empty text clears that
	*  text, an absent key keeps it. The group is dropped when no text is left. */
	function mergeTexts(prev, patch, keys) {
		const out = { ...prev };
		for (const k of keys) {
			if (!patch || !(k in patch)) continue;
			const t = optText(patch[k], k);
			if (t) out[k] = t;
			else delete out[k];
		}
		for (const k of Object.keys(out)) if (!keys.includes(k)) delete out[k];
		return Object.keys(out).length > 0 ? out : void 0;
	}
	var UNATTRACTIVE = ["reframe", "pointAndCall"];
	var UNSATISFYING = ["partner", "consequence"];
	function setOptional(p, key, value) {
		if (value === void 0) delete p[key];
		else p[key] = value;
	}
	var allTasks = (p) => [...p.invisible, ...p.difficult];
	/** Trimmed, non-empty task texts deduplicated with sameText across both lists (hide first). */
	function cleanTaskTexts(hide, block) {
		const seen = [];
		const clean = (list, field) => {
			if (!Array.isArray(list)) throw invalid$2({ field });
			const out = [];
			for (const raw of list) {
				const t = optText(raw, field);
				if (!t || seen.some((s) => sameText(s, t))) continue;
				seen.push(t);
				out.push(t);
			}
			return out;
		};
		return {
			hide: clean(hide, "hide"),
			block: clean(block, "block")
		};
	}
	/** Maps the task with `taskId`; throws NOT_FOUND when neither list has it. */
	function patchPlanTask(plan, taskId, change) {
		if (!allTasks(plan).some((t) => t.id === taskId)) throw new DomainError("NOT_FOUND", {
			planId: plan.id,
			taskId
		});
		const map = (list) => list.map((t) => t.id === taskId ? change(t) : t);
		return {
			...plan,
			invisible: map(plan.invisible),
			difficult: map(plan.difficult)
		};
	}
	/** Inserts after every event with an earlier or equal (date, at), so the list stays ascending. */
	function insertEvent(events, ev) {
		let i = events.length;
		while (i > 0) {
			const prev = events[i - 1];
			if (!prev || prev.date < ev.date || prev.date === ev.date && prev.at <= ev.at) break;
			i--;
		}
		return [
			...events.slice(0, i),
			ev,
			...events.slice(i)
		];
	}
	var isSlipOn = (date) => (ev) => ev.type === "slip" && ev.date === date;
	/** SPEC §13.6. Trims text, drops empty optional groups, builds the statement (none for empty text),
	*  dedupes tasks with sameText across both lists, and gives each task createdAt = now. The plan starts
	*  today with its first review FIRST_REVIEW_DAYS ahead. Ids: the plan's (input.id or newId), then one
	*  per task, hide tasks first. */
	var createBreakPlan = (data, { draft, id }, ctx) => {
		const can = canStartPlan(data, draft.entryId);
		if (!can.ok) {
			if (can.reason === "notFound") throw new DomainError("NOT_FOUND", { entryId: draft.entryId });
			throw new DomainError("PLAN_NOT_ELIGIBLE", {
				reason: can.reason,
				...can.planId ? { planId: can.planId } : {}
			});
		}
		if (id !== void 0 && data.breakPlans[id]) throw invalid$2({
			id,
			reason: "exists"
		});
		const texts = cleanTaskTexts(draft.hide, draft.block);
		if (texts.hide.length + texts.block.length === 0) throw new DomainError("PLAN_INCOMPLETE");
		const identityId = draft.identityId === void 0 ? void 0 : requireIdentity(data, draft.identityId);
		const precedingEntryId = draft.precedingEntryId === void 0 ? void 0 : requireCueEntry(data, draft.entryId, draft.precedingEntryId);
		const feelings = requireFeelings(draft.feelings);
		const need = draft.need === void 0 ? void 0 : requireNeed(draft.need);
		const needNote = need === "other" ? optText(draft.needNote, "needNote") : void 0;
		const people = optText(draft.people, "people");
		const statement = buildStatement(draft.statementKind, draft.statementText);
		const unattractive = mergeTexts(void 0, draft.unattractive, UNATTRACTIVE);
		const unsatisfying = mergeTexts(void 0, draft.unsatisfying, UNSATISFYING);
		const planId = id ?? ctx.newId();
		if (data.breakPlans[planId]) throw invalid$2({
			id: planId,
			reason: "exists"
		});
		const task = (text) => ({
			id: ctx.newId(),
			text,
			createdAt: ctx.now
		});
		return putPlans$1(data, [{
			id: planId,
			entryId: draft.entryId,
			...identityId ? { identityId } : {},
			...statement ? { statement } : {},
			cue: {
				...precedingEntryId ? { precedingEntryId } : {},
				feelings,
				...people ? { people } : {}
			},
			...need ? { need } : {},
			...needNote ? { needNote } : {},
			invisible: texts.hide.map(task),
			difficult: texts.block.map(task),
			...unattractive ? { unattractive } : {},
			...unsatisfying ? { unsatisfying } : {},
			events: [],
			reviews: [],
			startDate: ctx.today,
			status: "active",
			reviewOn: addDays(ctx.today, 7),
			createdAt: ctx.now,
			updatedAt: ctx.now
		}]);
	};
	/** A top-level key present with undefined clears that field; empty text clears it; a statement with
	*  empty text clears the statement. `cue`, `unattractive` and `unsatisfying` merge by key the same way
	*  (a key present with undefined or empty text clears it, an absent key keeps it), so a form may send
	*  only the field it edited. `needNote` survives only while need is 'other'. New references get the
	*  create checks; an unchanged identity or cue entry is kept even if it has since been archived. */
	var updateBreakPlan = (data, { id, patch }, ctx) => {
		const plan = activePlan(data, id);
		const next = {
			...plan,
			cue: { ...plan.cue }
		};
		if ("identityId" in patch) {
			const i = patch.identityId;
			setOptional(next, "identityId", i === void 0 || i === plan.identityId ? i : requireIdentity(data, i));
		}
		if ("statement" in patch) setOptional(next, "statement", patch.statement && buildStatement(patch.statement.kind, patch.statement.text));
		const cue = patch.cue;
		if (cue !== void 0) {
			if ("precedingEntryId" in cue) {
				const c = cue.precedingEntryId;
				const kept = c === void 0 || c === plan.cue.precedingEntryId ? c : requireCueEntry(data, plan.entryId, c);
				if (kept === void 0) delete next.cue.precedingEntryId;
				else next.cue.precedingEntryId = kept;
			}
			if (cue.feelings !== void 0) next.cue.feelings = requireFeelings(cue.feelings);
			if ("people" in cue) {
				const people = optText(cue.people, "people");
				if (people) next.cue.people = people;
				else delete next.cue.people;
			}
		}
		if ("need" in patch) setOptional(next, "need", patch.need === void 0 ? void 0 : requireNeed(patch.need));
		if ("needNote" in patch) setOptional(next, "needNote", optText(patch.needNote, "needNote"));
		if (next.need !== "other") delete next.needNote;
		if ("unattractive" in patch) setOptional(next, "unattractive", patch.unattractive && mergeTexts(plan.unattractive, patch.unattractive, UNATTRACTIVE));
		if ("unsatisfying" in patch) setOptional(next, "unsatisfying", patch.unsatisfying && mergeTexts(plan.unsatisfying, patch.unsatisfying, UNSATISFYING));
		return commit(data, plan, next, ctx.now);
	};
	/** Appends to the lever's list. The text must not be empty, or a duplicate (sameText) of any task in
	*  either list. */
	var addPlanTask = (data, input, ctx) => {
		const plan = activePlan(data, input.planId);
		if (input.lever !== "hide" && input.lever !== "block") throw invalid$2({ lever: input.lever });
		const text = optText(input.text, "text");
		if (!text) throw invalid$2({ reason: "empty" });
		if (allTasks(plan).some((t) => sameText(t.text, text))) throw invalid$2({ reason: "duplicate" });
		const taskId = input.id ?? ctx.newId();
		if (allTasks(plan).some((t) => t.id === taskId)) throw invalid$2({
			taskId,
			reason: "exists"
		});
		const task = {
			id: taskId,
			text,
			createdAt: ctx.now
		};
		return putPlans$1(data, [{
			...input.lever === "hide" ? {
				...plan,
				invisible: [...plan.invisible, task]
			} : {
				...plan,
				difficult: [...plan.difficult, task]
			},
			updatedAt: ctx.now
		}]);
	};
	/** Ticking a task that is already done is a no-op. */
	var completePlanTask = (data, { planId, taskId }, ctx) => {
		const plan = activePlan(data, planId);
		return commit(data, plan, patchPlanTask(plan, taskId, (t) => t.doneAt ? t : {
			...t,
			doneAt: ctx.now
		}), ctx.now);
	};
	/** Unticking a task that is not done is a no-op. */
	var uncompletePlanTask = (data, { planId, taskId }, ctx) => {
		const plan = activePlan(data, planId);
		return commit(data, plan, patchPlanTask(plan, taskId, (t) => {
			if (!t.doneAt) return t;
			const open = { ...t };
			delete open.doneAt;
			return open;
		}), ctx.now);
	};
	/** At least one task must remain across both lists (INVALID_INPUT { reason: 'lastTask' }). */
	var removePlanTask = (data, { planId, taskId }, ctx) => {
		const plan = activePlan(data, planId);
		const tasks = allTasks(plan);
		if (!tasks.some((t) => t.id === taskId)) throw new DomainError("NOT_FOUND", {
			planId,
			taskId
		});
		if (tasks.length <= 1) throw invalid$2({ reason: "lastTask" });
		const keep = (list) => list.filter((t) => t.id !== taskId);
		return putPlans$1(data, [{
			...plan,
			invisible: keep(plan.invisible),
			difficult: keep(plan.difficult),
			updatedAt: ctx.now
		}]);
	};
	/** Appends { date: today, at: now, type: 'avoided' }. At most AVOID_DAILY_CAP per logical day
	*  (INVALID_INPUT { reason: 'dailyCap' }). Works on days the entry is not scheduled. */
	var logAvoided = (data, { planId }, ctx) => {
		const plan = activePlan(data, planId);
		if (avoidedOn(plan, ctx.today) >= 20) throw invalid$2({ reason: "dailyCap" });
		const ev = {
			date: ctx.today,
			at: ctx.now,
			type: "avoided"
		};
		return putPlans$1(data, [{
			...plan,
			events: insertEvent(plan.events, ev),
			updatedAt: ctx.now
		}]);
	};
	/** "Ghi nhầm, bỏ 1 lần": removes today's latest avoided event. A no-op when there is none. */
	var unlogAvoided = (data, { planId }, ctx) => {
		const plan = activePlan(data, planId);
		const i = plan.events.findLastIndex((ev) => ev.type === "avoided" && ev.date === ctx.today);
		if (i < 0) return data;
		return putPlans$1(data, [{
			...plan,
			events: plan.events.filter((_, j) => j !== i),
			updatedAt: ctx.now
		}]);
	};
	/** One slip per logical day. The first call appends { date: today, at: now, type: 'slip' } (with the
	*  note when it has text). A repeat only updates the note: undefined keeps it, empty text clears it.
	*  With `date`, only the note of the slip on that date changes, and a missing slip is a no-op: a slip
	*  dialog bound to its slip never logs a second one when the logical day rolls over while it is open.
	*  Avoided events are never touched. */
	var logSlip = (data, { planId, cueNote, date }, ctx) => {
		const plan = activePlan(data, planId);
		if (date !== void 0 && !isDateKey(date)) throw invalid$2({ date });
		const note = optText(cueNote, "cueNote");
		const i = plan.events.findIndex(isSlipOn(date ?? ctx.today));
		const current = plan.events[i];
		if (!current) {
			if (date !== void 0) return data;
			const ev = {
				date: ctx.today,
				at: ctx.now,
				type: "slip",
				...note ? { cueNote: note } : {}
			};
			return putPlans$1(data, [{
				...plan,
				events: insertEvent(plan.events, ev),
				updatedAt: ctx.now
			}]);
		}
		if (cueNote === void 0 || current.cueNote === note) return data;
		const edited = { ...current };
		if (note) edited.cueNote = note;
		else delete edited.cueNote;
		return putPlans$1(data, [{
			...plan,
			events: plan.events.map((ev, j) => j === i ? edited : ev),
			updatedAt: ctx.now
		}]);
	};
	/** "Bỏ ghi lỡ": removes today's slip. A no-op when there is none. */
	var clearSlip = (data, { planId }, ctx) => {
		const plan = activePlan(data, planId);
		const isToday = isSlipOn(ctx.today);
		if (!plan.events.some(isToday)) return data;
		return putPlans$1(data, [{
			...plan,
			events: plan.events.filter((ev) => !isToday(ev)),
			updatedAt: ctx.now
		}]);
	};
	/** "Để sau" or a lever chosen on the two-slips check: hides the check until the next slip
	*  (slipCheckAcked). A no-op without a slip. */
	var ackSlipCheck = (data, { planId }, ctx) => {
		const plan = activePlan(data, planId);
		return commit(data, plan, slipCheckAcked(plan, ctx.today), ctx.now);
	};
	/** Appends { on: today, at: now, helped?, cue? }, replacing a review already recorded today (the
	*  replacement takes the new `at`), and moves the next review NEXT_REVIEW_DAYS ahead. `helped` must be
	*  'unsure' or a lever the plan uses (usedLevers); otherwise INVALID_INPUT { reason: 'unusedLever' }.
	*  Answers are optional. */
	var recordPlanReview = (data, { planId, helped, cue }, ctx) => {
		const plan = activePlan(data, planId);
		if (helped !== void 0 && helped !== "unsure") {
			if (!LEVERS$1.includes(helped)) throw invalid$2({ helped });
			if (!usedLevers(plan).includes(helped)) throw invalid$2({
				helped,
				reason: "unusedLever"
			});
		}
		if (cue !== void 0 && !CUE_ANSWERS.includes(cue)) throw invalid$2({ cue });
		const review = {
			on: ctx.today,
			at: ctx.now,
			...helped ? { helped } : {},
			...cue ? { cue } : {}
		};
		const others = plan.reviews.filter((r) => r.on !== ctx.today);
		const at = others.findIndex((r) => r.on > ctx.today);
		const reviews = at < 0 ? [...others, review] : [
			...others.slice(0, at),
			review,
			...others.slice(at)
		];
		return commit(data, plan, {
			...plan,
			reviews,
			reviewOn: addDays(ctx.today, 28)
		}, ctx.now);
	};
	/** "Để sau" on the review block: the review comes back SNOOZE_REVIEW_DAYS later. A no-op when the
	*  review is not due. */
	var snoozePlanReview = (data, { planId }, ctx) => {
		const plan = activePlan(data, planId);
		if (!reviewDue(plan, ctx.today)) return data;
		return commit(data, plan, {
			...plan,
			reviewOn: addDays(ctx.today, 7)
		}, ctx.now);
	};
	/** active -> ended: endedAt = now, reviewOn removed. Events, tasks and reviews stay as history. An ended
	*  plan throws PLAN_NOT_ACTIVE, like every plan command. */
	var endBreakPlan = (data, { id }, ctx) => putPlans$1(data, [endedPlan(activePlan(data, id), ctx.now)]);
	// src/domain/activityIcon.ts
	var ACTIVITY_ICONS = [
		"bed",
		"pillow",
		"alarm",
		"nap",
		"lamp",
		"eyeMask",
		"toothbrush",
		"shower",
		"faceWash",
		"razor",
		"comb",
		"skincare",
		"toilet",
		"coffee",
		"tea",
		"water",
		"riceBowl",
		"noodles",
		"meal",
		"banhMi",
		"fruit",
		"cook",
		"milk",
		"run",
		"walk",
		"gym",
		"yoga",
		"bike",
		"swim",
		"football",
		"badminton",
		"pill",
		"laptop",
		"book",
		"notebook",
		"code",
		"meeting",
		"call",
		"mail",
		"briefcase",
		"study",
		"motorbike",
		"car",
		"bus",
		"train",
		"home",
		"office",
		"school",
		"broom",
		"laundry",
		"dishes",
		"plant",
		"trash",
		"market",
		"kid",
		"pet",
		"phone",
		"tv",
		"game",
		"music",
		"social",
		"camera",
		"guitar",
		"paint",
		"sofa",
		"meditate",
		"journal",
		"breathe",
		"family",
		"love",
		"park",
		"sunshine",
		"candle"
	];
	var KNOWN = new Set(ACTIVITY_ICONS);
	var isActivityIcon = (v) => typeof v === "string" && KNOWN.has(v);
	var isEntryIcon = (v) => v === "dot" || isActivityIcon(v);
	/** Lowercase, with diacritics, as the words appear in a label. A keyword is matched as whole words; the
	*  longest one found wins, so "tắm cho con" beats "tắm" and "làm việc nhà" beats "làm việc". */
	var ICON_KEYWORDS = {
		bed: [
			"lên giường",
			"đi ngủ",
			"ngủ sớm",
			"ngủ đêm",
			"dọn giường",
			"gấp chăn",
			"trải ga giường",
			"ngủ"
		],
		pillow: [
			"ôm gối",
			"kê gối",
			"thay vỏ gối",
			"giặt vỏ gối",
			"phơi chăn gối",
			"chăn gối",
			"nằm xuống"
		],
		alarm: [
			"báo thức",
			"đặt báo thức",
			"tắt báo thức",
			"chuông báo thức",
			"dậy sớm",
			"thức dậy",
			"ngủ dậy",
			"hẹn giờ"
		],
		nap: [
			"ngủ trưa",
			"nghỉ trưa",
			"chợp mắt",
			"ngả lưng",
			"ngủ gật",
			"ngủ bù",
			"nằm nghỉ trưa"
		],
		lamp: [
			"đèn ngủ",
			"bật đèn ngủ",
			"tắt đèn",
			"tắt điện",
			"tắt đèn đi ngủ",
			"bật đèn",
			"giảm ánh sáng"
		],
		eyeMask: [
			"bịt mắt",
			"đeo bịt mắt",
			"bịt mắt ngủ",
			"nghỉ mắt",
			"cho mắt nghỉ",
			"thư giãn mắt",
			"nhắm mắt nghỉ"
		],
		toothbrush: [
			"đánh răng",
			"chải răng",
			"súc miệng",
			"vệ sinh răng miệng",
			"chỉ nha khoa",
			"tăm nước"
		],
		shower: [
			"tắm",
			"đi tắm",
			"tắm rửa",
			"tắm gội",
			"gội đầu",
			"tắm nước nóng",
			"tắm nước lạnh",
			"tắm tối"
		],
		faceWash: [
			"rửa mặt",
			"sữa rửa mặt",
			"tẩy trang",
			"rửa tay",
			"vệ sinh cá nhân",
			"rửa mặt sáng"
		],
		razor: [
			"cạo râu",
			"tỉa râu",
			"cạo mặt",
			"tỉa ria mép",
			"cạo lông",
			"dao cạo"
		],
		comb: [
			"chải tóc",
			"chải đầu",
			"sấy tóc",
			"làm tóc",
			"buộc tóc",
			"tạo kiểu tóc",
			"cắt tóc",
			"chải chuốt"
		],
		skincare: [
			"dưỡng da",
			"skincare",
			"chăm sóc da",
			"bôi kem",
			"kem dưỡng",
			"kem chống nắng",
			"đắp mặt nạ",
			"trang điểm",
			"bôi kem dưỡng ẩm"
		],
		toilet: [
			"đi vệ sinh",
			"nhà vệ sinh",
			"đi toilet",
			"toilet",
			"đi wc",
			"đi nặng",
			"đi tiểu"
		],
		coffee: [
			"cà phê",
			"uống cà phê",
			"pha cà phê",
			"cà phê sáng",
			"cà phê sữa",
			"đi cà phê",
			"bạc xỉu",
			"cafe"
		],
		tea: [
			"trà",
			"uống trà",
			"pha trà",
			"ấm trà",
			"trà đá",
			"trà xanh",
			"trà sữa",
			"chè xanh"
		],
		water: [
			"uống nước",
			"uống đủ nước",
			"nước lọc",
			"uống nước ấm",
			"cốc nước",
			"ly nước",
			"bình nước",
			"rót nước"
		],
		riceBowl: [
			"ăn cơm",
			"cơm",
			"cơm trưa",
			"cơm tối",
			"cơm nhà",
			"cơm văn phòng",
			"cơm hộp",
			"cơm bụi",
			"ăn cơm trưa"
		],
		noodles: [
			"phở",
			"bún",
			"ăn phở",
			"ăn bún",
			"bún chả",
			"bún bò",
			"hủ tiếu",
			"miến",
			"mì tôm",
			"ăn mì"
		],
		meal: [
			"bữa ăn",
			"ăn sáng",
			"ăn trưa",
			"ăn tối",
			"bữa sáng",
			"bữa trưa",
			"bữa tối",
			"ăn uống",
			"đi ăn",
			"ăn nhà hàng"
		],
		banhMi: [
			"bánh mì",
			"ăn bánh mì",
			"bánh mì pate",
			"bánh mì trứng",
			"bánh mì ốp la",
			"bánh mì kẹp"
		],
		fruit: [
			"hoa quả",
			"trái cây",
			"ăn hoa quả",
			"ăn trái cây",
			"ăn táo",
			"ăn chuối",
			"tráng miệng",
			"nước ép",
			"sinh tố",
			"uống nước ép"
		],
		cook: [
			"nấu ăn",
			"nấu",
			"nấu cơm",
			"nấu nướng",
			"làm cơm",
			"nấu bữa sáng",
			"nấu bữa tối",
			"nấu canh"
		],
		milk: [
			"sữa",
			"uống sữa",
			"sữa tươi",
			"sữa đậu nành",
			"sữa hạt",
			"sữa chua"
		],
		run: [
			"chạy bộ",
			"chạy bộ buổi sáng",
			"chạy bộ buổi tối",
			"chạy bộ quanh hồ",
			"chạy máy chạy bộ",
			"chạy 5km",
			"chạy marathon",
			"jogging"
		],
		walk: [
			"đi bộ",
			"đi bộ buổi sáng",
			"đi bộ sau ăn",
			"đi bộ quanh hồ",
			"đi bộ thể dục",
			"đi bộ 10000 bước",
			"tản bộ",
			"đi dạo",
			"đi bộ đi làm",
			"bước"
		],
		gym: [
			"tập tạ",
			"tập gym",
			"đi gym",
			"gym",
			"nâng tạ",
			"tập thể hình",
			"tập sức mạnh",
			"chống đẩy",
			"hít đất"
		],
		yoga: [
			"yoga",
			"tập yoga",
			"giãn cơ",
			"kéo giãn cơ",
			"stretching",
			"tập khởi động",
			"khởi động cơ thể",
			"pilates",
			"tập thể dục buổi sáng",
			"aerobic",
			"tập thể dục"
		],
		bike: [
			"đạp xe",
			"đi xe đạp",
			"xe đạp",
			"đạp xe thể dục",
			"đạp xe đi làm",
			"đạp xe quanh hồ",
			"đạp xe tại chỗ",
			"cycling"
		],
		swim: [
			"bơi",
			"bơi lội",
			"đi bơi",
			"tập bơi",
			"bể bơi",
			"hồ bơi",
			"bơi sải",
			"bơi ếch",
			"tắm biển"
		],
		football: [
			"đá bóng",
			"đá banh",
			"bóng đá",
			"đá phủi",
			"đá sân 5",
			"đá sân 7",
			"futsal",
			"đá bóng với bạn"
		],
		badminton: [
			"cầu lông",
			"đánh cầu",
			"đánh cầu lông",
			"chơi cầu lông",
			"badminton",
			"đá cầu"
		],
		pill: [
			"uống thuốc",
			"uống vitamin",
			"vitamin",
			"thuốc bổ",
			"thực phẩm chức năng",
			"dầu cá",
			"uống canxi"
		],
		laptop: [
			"máy tính",
			"laptop",
			"ngồi máy tính",
			"làm việc trên máy tính",
			"làm việc online",
			"làm việc từ xa",
			"làm slide",
			"soạn tài liệu",
			"khởi động máy",
			"khởi động máy tính",
			"bật máy tính"
		],
		book: [
			"đọc sách",
			"đọc truyện",
			"đọc tiểu thuyết",
			"đọc ebook",
			"đọc báo",
			"đọc 10 trang",
			"sách"
		],
		notebook: [
			"ghi chép",
			"ghi chú",
			"lên kế hoạch",
			"lập kế hoạch ngày",
			"viết to-do",
			"viết bài",
			"viết blog",
			"viết lách"
		],
		code: [
			"lập trình",
			"code",
			"viết code",
			"học code",
			"fix bug",
			"debug",
			"review code",
			"làm side project",
			"luyện leetcode"
		],
		meeting: [
			"họp",
			"họp nhóm",
			"họp team",
			"họp online",
			"họp giao ban",
			"họp daily",
			"meeting",
			"gặp khách hàng",
			"thảo luận nhóm"
		],
		call: [
			"gọi điện",
			"gọi video",
			"gọi zalo",
			"gọi khách hàng",
			"gọi lại",
			"nghe máy",
			"call",
			"gọi điện thoại",
			"nghe điện thoại"
		],
		mail: [
			"email",
			"mail",
			"check mail",
			"đọc email",
			"trả lời email",
			"kiểm tra email",
			"gửi mail",
			"hộp thư"
		],
		briefcase: [
			"làm việc",
			"công việc",
			"đi làm",
			"vào làm",
			"giờ làm việc",
			"ca làm",
			"tăng ca",
			"làm thêm",
			"hết giờ làm",
			"tan làm",
			"tan ca"
		],
		study: [
			"học bài",
			"ôn thi",
			"tự học",
			"học tiếng anh",
			"học từ vựng",
			"làm bài tập",
			"học online",
			"học thêm",
			"luyện đề"
		],
		motorbike: [
			"xe máy",
			"đi xe máy",
			"chạy xe đi làm",
			"lái xe máy",
			"đổ xăng",
			"rửa xe máy",
			"xe ôm",
			"chạy grab",
			"chạy xe máy"
		],
		car: [
			"ô tô",
			"xe hơi",
			"lái ô tô",
			"lái xe",
			"đi ô tô",
			"bắt taxi",
			"đi taxi",
			"rửa xe ô tô",
			"lái xe đi làm"
		],
		bus: [
			"xe buýt",
			"đi xe buýt",
			"bắt xe buýt",
			"chờ xe buýt",
			"xe đưa đón",
			"xe khách",
			"đi xe khách"
		],
		train: [
			"metro",
			"đi metro",
			"đi tàu",
			"tàu điện",
			"đi tàu điện",
			"tàu hỏa",
			"đi tàu hỏa",
			"đường sắt trên cao"
		],
		home: [
			"về nhà",
			"ở nhà",
			"đi làm về",
			"tan làm về nhà",
			"về đến nhà",
			"về quê",
			"ra khỏi nhà"
		],
		office: [
			"đến công ty",
			"lên công ty",
			"đến văn phòng",
			"chấm công",
			"vào ca",
			"tới công ty",
			"vào công ty",
			"lên văn phòng",
			"tới văn phòng"
		],
		school: [
			"trường học",
			"đến trường",
			"đi học",
			"lên lớp",
			"vào lớp",
			"tan học",
			"lên giảng đường"
		],
		broom: [
			"quét nhà",
			"lau nhà",
			"quét dọn",
			"dọn dẹp",
			"dọn nhà",
			"dọn phòng",
			"hút bụi",
			"lau dọn",
			"việc nhà",
			"công việc nhà",
			"dọn bàn làm việc",
			"làm việc nhà"
		],
		laundry: [
			"giặt đồ",
			"giặt quần áo",
			"bật máy giặt",
			"phơi đồ",
			"phơi quần áo",
			"gấp quần áo",
			"là quần áo",
			"ủi đồ"
		],
		dishes: [
			"rửa bát",
			"rửa chén",
			"rửa bát đĩa",
			"rửa chén bát",
			"dọn mâm",
			"rửa bát sau bữa tối"
		],
		plant: [
			"tưới cây",
			"tưới hoa",
			"tưới rau",
			"chăm cây",
			"trồng cây",
			"làm vườn",
			"bón phân",
			"tỉa cây"
		],
		trash: [
			"đổ rác",
			"đi đổ rác",
			"vứt rác",
			"bỏ rác",
			"gom rác",
			"phân loại rác"
		],
		market: [
			"đi chợ",
			"đi siêu thị",
			"mua thức ăn",
			"mua đồ ăn",
			"mua rau",
			"đi mua đồ",
			"mua sắm",
			"mua đồ tạp hóa"
		],
		kid: [
			"đưa con đi học",
			"đón con",
			"đưa đón con",
			"chơi với con",
			"cho con ăn",
			"chăm con",
			"kèm con học",
			"ru con ngủ",
			"tắm cho con"
		],
		pet: [
			"thú cưng",
			"chăm thú cưng",
			"cho chó ăn",
			"cho mèo ăn",
			"dắt chó đi dạo",
			"dọn cát mèo",
			"tắm cho chó",
			"chơi với mèo"
		],
		phone: [
			"lướt điện thoại",
			"xem điện thoại",
			"dùng điện thoại",
			"cất điện thoại",
			"sạc điện thoại",
			"lướt web",
			"đọc tin tức",
			"đọc báo mạng",
			"điện thoại"
		],
		tv: [
			"xem tv",
			"xem tivi",
			"tivi",
			"xem phim",
			"xem phim bộ",
			"xem netflix",
			"xem youtube",
			"xem thời sự",
			"xem bóng đá"
		],
		game: [
			"chơi game",
			"game",
			"chơi điện tử",
			"chơi game online",
			"chơi liên quân",
			"chơi pubg",
			"chơi ps5",
			"đánh cờ"
		],
		music: [
			"nghe nhạc",
			"nghe podcast",
			"nghe radio",
			"nghe sách nói",
			"hát karaoke",
			"karaoke",
			"đeo tai nghe"
		],
		social: [
			"mạng xã hội",
			"lướt facebook",
			"lướt tiktok",
			"facebook",
			"tiktok",
			"instagram",
			"nhắn tin",
			"trả lời tin nhắn",
			"đăng bài"
		],
		camera: [
			"chụp ảnh",
			"chụp hình",
			"quay video",
			"quay vlog",
			"chỉnh ảnh",
			"sửa ảnh",
			"selfie"
		],
		guitar: [
			"chơi đàn",
			"tập đàn",
			"đánh đàn",
			"học đàn",
			"chơi guitar",
			"tập guitar",
			"guitar",
			"ukulele",
			"tập piano",
			"chơi nhạc cụ"
		],
		paint: [
			"vẽ",
			"vẽ tranh",
			"tập vẽ",
			"học vẽ",
			"tô màu",
			"vẽ màu nước",
			"phác thảo",
			"ký họa"
		],
		sofa: [
			"nghỉ ngơi",
			"thư giãn",
			"nằm nghỉ",
			"ngồi nghỉ",
			"nghỉ giải lao",
			"nghỉ tay",
			"xả hơi",
			"nằm sofa",
			"chill"
		],
		meditate: [
			"thiền",
			"ngồi thiền",
			"thiền định",
			"thiền buổi sáng",
			"tĩnh tâm",
			"chánh niệm",
			"quán niệm"
		],
		journal: [
			"viết nhật ký",
			"ghi nhật ký",
			"nhật ký",
			"nhật ký biết ơn",
			"viết điều biết ơn",
			"nhìn lại ngày",
			"tổng kết ngày",
			"vào sổ",
			"viết vào sổ",
			"sổ tay"
		],
		breathe: [
			"hít thở",
			"hít thở sâu",
			"thở sâu",
			"tập thở",
			"bài tập thở",
			"thở bụng",
			"thở 4-7-8"
		],
		family: [
			"thời gian cho gia đình",
			"chơi với gia đình",
			"đi chơi cùng gia đình",
			"sum họp gia đình",
			"thăm bố mẹ",
			"thăm ông bà",
			"quây quần"
		],
		love: [
			"yêu thương",
			"hẹn hò",
			"đi hẹn hò",
			"người yêu",
			"ôm người thân",
			"nói lời yêu thương",
			"dành thời gian cho vợ",
			"dành thời gian cho chồng",
			"làm việc tốt"
		],
		park: [
			"ra ngoài trời",
			"công viên",
			"ra công viên",
			"hóng gió",
			"dã ngoại",
			"cắm trại",
			"đi picnic",
			"leo núi",
			"về với thiên nhiên"
		],
		sunshine: [
			"phơi nắng",
			"tắm nắng",
			"tắm nắng sáng",
			"đón nắng sớm",
			"nắng sớm",
			"ra nắng",
			"phơi nắng buổi sáng"
		],
		candle: [
			"thắp nến",
			"thắp hương",
			"thắp nhang",
			"cầu nguyện",
			"đi chùa",
			"đi lễ nhà thờ",
			"tụng kinh",
			"đọc kinh",
			"niệm phật",
			"cúng"
		]
	};
	/** Letters and digits kept, every other run one space, padded so a keyword matches whole words only:
	*  "Ngồi vào bàn, mở laptop" -> " ngồi vào bàn mở laptop ". */
	var words = (s) => ` ${s.replace(/[^\p{L}\p{N}]+/gu, " ").trim()} `;
	ACTIVITY_ICONS.flatMap((icon) => ICON_KEYWORDS[icon].map((k) => {
		const exact = words(normalizeVi(k));
		const folded = words(foldVi(k));
		return {
			icon,
			exact,
			folded: folded === exact || k.includes(" ") ? folded : void 0
		};
	}));
	/** Display order everywhere: Nhẹ quá, Vừa sức, Nặng quá. */
	var FEELS = [
		"light",
		"right",
		"heavy"
	];
	/** The done check-in of `habitId` on `date`, if any. */
	function doneOn(checkIns, habitId, date) {
		const c = getCheckIn(checkIns, habitId, date);
		return c?.status === "done" ? c : void 0;
	}
	/** Done check-ins of `h` with a feel, dated in [max(currentLevel(h, today).from, today − 27), today],
	*  newest first, at most `n`. */
	function recentFeels(h, checkIns, today, n = 3) {
		const floor = maxDateKey(currentLevel(h, today).from, addDays(today, -27));
		const out = [];
		for (let d = today; d >= floor && out.length < n; d = addDays(d, -1)) {
			const feel = doneOn(checkIns, h.id, d)?.feel;
			if (feel) out.push(feel);
		}
		return out;
	}
	/** recent[0] === 'heavy' -> 'heavy'; the FEEL_LIGHT_COUNT newest exist and are all 'light' -> 'light'. */
	function feelSignal(recent) {
		if (recent[0] === "heavy") return "heavy";
		const newest = recent.slice(0, 2);
		return newest.length === 2 && newest.every((f) => f === "light") ? "light" : void 0;
	}
	/** SPEC §14.6 rules 1–5, in order:
	*  1. not active, or missedTwice -> null (the amber block is the only advice);
	*  2. heavy -> shrink;
	*  3. upgrade eligible -> upgrade ('light' when the signal is light, else 'steady');
	*  4. light with a full window (considered >= th.window) and done < th.minDone -> cue;
	*  5. else null. */
	function levelAdvice(h, s, th) {
		if (h.lifecycle !== "active" || s.rhythm.state === "missedTwice") return null;
		const signal = s.feel.signal;
		if (signal === "heavy") return { kind: "shrink" };
		if (s.upgrade.eligible) return {
			kind: "upgrade",
			reason: signal === "light" ? "light" : "steady",
			done: s.upgrade.done,
			window: s.upgrade.window
		};
		if (signal === "light" && s.upgrade.considered >= th.window && s.upgrade.done < th.minDone) return { kind: "cue" };
		return null;
	}
	// src/domain/rhythm.ts
	/** Hard cap on any day walk (about ten years), so corrupted dates can never loop for long. */
	var MAX_WALK = 3660;
	function checkInKey(habitId, date) {
		return `${habitId}|${date}`;
	}
	function getCheckIn(checkIns, habitId, date) {
		return checkIns[checkInKey(habitId, date)];
	}
	var isMiss = (s) => s === "missed" || s === "implicitMiss";
	var isConsidered = (s) => s === "done" || isMiss(s);
	/** notCounted if !isScheduled(h,d) or d >= today; then the check-in status; else unconfirmed
	*  within backfillDays of today, implicitMiss when older. */
	function dayStatus(h, checkIns, d, today, backfillDays) {
		if (d >= today || !isScheduled(h, d)) return "notCounted";
		const c = getCheckIn(checkIns, h.id, d);
		if (c) return c.status;
		return diffDays(today, d) <= backfillDays ? "unconfirmed" : "implicitMiss";
	}
	/** paused -> 'paused'; today's check-in done/skipped -> that; today < startDate -> 'beforeStart';
	*  !isScheduled -> 'notScheduled'; else 'pending'. (Retired habits are never rendered.)
	*  The check-in comes before the start date so a bonus tap on a before-start habit shows as done and a
	*  re-tap can undo it (SPEC Flow C 3–4). Rhythm numbers ignore that rep: isScheduled is false before
	*  startDate. */
	function todayState(h, checkIns, today) {
		if (h.lifecycle === "paused" || isPaused(h, today)) return "paused";
		const c = getCheckIn(checkIns, h.id, today);
		if (c?.status === "done" || c?.status === "skipped") return c.status;
		if (today < h.startDate) return "beforeStart";
		return isScheduled(h, today) ? "pending" : "notScheduled";
	}
	/** Days since 1970-01-01 of the DateKey at `s[at…]`, as diffDays counts them; NaN for anything addDays
	*  never produces (a malformed key, a day past the month's end, a year before 0100). Integer arithmetic
	*  (days_from_civil), so reading every check-in of a large document stays cheap. */
	function dayNumber(s, at = 0) {
		if (s.length - at !== 10 || s.charCodeAt(at + 4) !== 45 || s.charCodeAt(at + 7) !== 45) return NaN;
		const y = digits(s, at, at + 4);
		const m = digits(s, at + 5, at + 7);
		const d = digits(s, at + 8, at + 10);
		if (!(y >= 100 && m >= 1 && m <= 12 && d >= 1 && d <= monthDays(y, m))) return NaN;
		const yy = m <= 2 ? y - 1 : y;
		const era = Math.floor(yy / 400);
		const yoe = yy - era * 400;
		const doy = Math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1;
		return era * 146097 + yoe * 365 + Math.floor(yoe / 4) - Math.floor(yoe / 100) + doy - 719468;
	}
	function digits(s, from, to) {
		let n = 0;
		for (let i = from; i < to; i++) {
			const c = s.charCodeAt(i) - 48;
			if (c < 0 || c > 9) return NaN;
			n = n * 10 + c;
		}
		return n;
	}
	var monthDays = (y, m) => m === 2 ? y % 4 === 0 && (y % 100 !== 0 || y % 400 === 0) ? 29 : 28 : m === 4 || m === 6 || m === 9 || m === 11 ? 30 : 31;
	/** weekdayOf for a day number: 1970-01-01 was a Thursday. */
	var weekdayOfDay = (day) => (day % 7 + 11) % 7;
	function maskOf(s) {
		let mask = 0;
		for (const d of scheduleDays(s)) mask |= 1 << d;
		return mask;
	}
	/** Index of the last of `xs` (ascending) at or before `day`; −1 when none is. */
	function lastAtOrBefore(xs, day) {
		let lo = 0;
		let hi = xs.length;
		while (lo < hi) {
			const mid = lo + hi >>> 1;
			if (xs[mid] <= day) lo = mid + 1;
			else hi = mid;
		}
		return lo - 1;
	}
	var NO_CHECK_INS = /* @__PURE__ */ new Map();
	/** `source` is either the habit's check-ins by day (from indexCheckIns), or the document's check-ins,
	*  looked up by key per visited day: no pass over all of them, for callers that ask about one habit. */
	function habitDays(h, todayKey, backfillDays, source) {
		const today = dayNumber(todayKey);
		const start = dayNumber(h.startDate);
		const low = Math.max(start, today - (backfillDays > MAX_WALK ? backfillDays : MAX_WALK));
		const runs = [];
		let ordered = true;
		for (const p of h.pauses) {
			const from = dayNumber(p.from);
			const to = p.to === void 0 ? 1e400 : dayNumber(p.to);
			if (!(from <= today && to > low && to > from)) continue;
			if (runs.length > 0 && from < runs.at(-1).from) ordered = false;
			runs.push({
				from,
				to
			});
		}
		if (!ordered) runs.sort((a, b) => a.from - b.from);
		const pauseFrom = [];
		const pauseTo = [];
		for (const { from, to } of runs) {
			const last = pauseTo.length - 1;
			if (last >= 0 && from <= pauseTo[last]) pauseTo[last] = Math.max(pauseTo[last], to);
			else {
				pauseFrom.push(from);
				pauseTo.push(to);
			}
		}
		const list = h.schedules;
		const order = list.map((s, i) => ({
			from: dayNumber(s.from),
			i
		}));
		if (order.some((x, k) => k > 0 && x.from < order[k - 1].from)) order.sort((a, b) => a.from - b.from || a.i - b.i);
		const masks = /* @__PURE__ */ new Map();
		const maskAt = (i) => {
			let m = masks.get(i);
			if (m === void 0) masks.set(i, m = maskOf(list[i].value));
			return m;
		};
		let latest = -1;
		const segFrom = [];
		const segMask = [];
		for (const { from, i } of order) {
			latest = Math.max(latest, i);
			segFrom.push(from);
			segMask.push(maskAt(latest));
		}
		const checkInOn = source instanceof Map ? (day) => source.get(day) : (day) => getCheckIn(source, h.id, addDays(todayKey, day - today));
		return {
			retired: h.lifecycle === "retired",
			todayKey,
			today,
			start,
			floor: Math.max(start, today - MAX_WALK),
			backfillDays,
			checkInOn,
			pauseFrom,
			pauseTo,
			segFrom,
			segMask,
			firstMask: list.length > 0 ? maskAt(0) : 0
		};
	}
	var dayKey = (v, day) => addDays(v.todayKey, day - v.today);
	/** isScheduled, for a day in [v.floor, today]. */
	function scheduledOn(v, day) {
		if (v.retired || day < v.start) return false;
		const p = lastAtOrBefore(v.pauseFrom, day);
		if (p >= 0 && day < v.pauseTo[p]) return false;
		const k = lastAtOrBefore(v.segFrom, day);
		return ((k >= 0 ? v.segMask[k] : v.firstMask) & 1 << weekdayOfDay(day)) !== 0;
	}
	/** dayStatus of a scheduled day before today. */
	function statusOn(v, day) {
		const c = v.checkInOn(day);
		if (c) return c.status;
		return v.today - day <= v.backfillDays ? "unconfirmed" : "implicitMiss";
	}
	/** Calls `visit` with each scheduled day from `from` (before today) down to `lowest` (not before the
	*  start date), newest first, and its dayStatus, until `visit` returns false. Paused runs, and a schedule
	*  naming no weekday, are stepped over whole; any other day off the schedule is at most six days from
	*  the next one on it. */
	function walkBack(v, from, lowest, visit) {
		if (v.retired) return;
		let p = lastAtOrBefore(v.pauseFrom, from);
		let k = lastAtOrBefore(v.segFrom, from);
		for (let day = from; day >= lowest;) {
			while (p >= 0 && v.pauseFrom[p] > day) p--;
			if (p >= 0 && day < v.pauseTo[p]) {
				day = v.pauseFrom[p] - 1;
				continue;
			}
			while (k >= 0 && v.segFrom[k] > day) k--;
			const mask = k >= 0 ? v.segMask[k] : v.firstMask;
			if (mask === 0) {
				if (k < 0) return;
				day = v.segFrom[k] - 1;
				continue;
			}
			if (mask & 1 << weekdayOfDay(day) && !visit(day, statusOn(v, day))) return;
			day--;
		}
	}
	/** Today joins the considered days only as a scheduled done day: a bonus rep is a vote, not rhythm. */
	var todayCountsAsDone = (v) => v.checkInOn(v.today)?.status === "done" && scheduledOn(v, v.today);
	/** How many days the newest-n walk keeps: none for n <= 0, else ⌈n⌉, and every one for NaN. */
	var upTo = (n) => n > 0 ? Math.ceil(n) : n <= 0 ? 0 : 1e400;
	/** The newest `limit` considered days, newest first: today when it is a scheduled done day and not
	*  before `lowest`, then the past walked back to `lowest`. */
	function consideredDays(v, limit, lowest) {
		const out = [];
		if (limit <= 0) return out;
		if (v.today >= lowest && todayCountsAsDone(v)) out.push({
			day: v.today,
			done: true
		});
		if (out.length < limit) walkBack(v, v.today - 1, lowest, (day, s) => {
			if (isConsidered(s)) out.push({
				day,
				done: s === "done"
			});
			return out.length < limit;
		});
		return out;
	}
	var doneOf = (days) => days.filter((d) => d.done).length;
	/** SPEC §8.5 rules 1–5, over at most MAX_WALK days. */
	function rhythmOf(v) {
		if (v.checkInOn(v.today)?.status === "done") return {
			state: "onTrack",
			pending: []
		};
		const collected = [];
		walkBack(v, v.today - 1, v.floor, (day, s) => {
			if (s === "skipped") return true;
			if (s === "done") return false;
			collected.push({
				date: dayKey(v, day),
				status: s
			});
			return collected.length < 2;
		});
		const lastMiss = collected.find((c) => isMiss(c.status))?.date;
		const withMiss = lastMiss === void 0 ? {} : { lastMiss };
		if (collected.length === 0) return {
			state: "onTrack",
			pending: []
		};
		const pending = collected.filter((c) => c.status === "unconfirmed").map((c) => c.date);
		if (pending.length > 0) return {
			state: "unconfirmed",
			pending,
			...withMiss
		};
		return {
			state: collected.length === 1 ? "missedOnce" : "missedTwice",
			pending: [],
			...withMiss
		};
	}
	/** Counts each considered done day whose previous considered day, within the walked range, was a miss.
	*  Driven by the habit's done check-ins: each looks back only to the considered day before it, and two
	*  done days never look over the same day, so the cost follows the check-ins, not the habit's age. */
	function recoveriesOf(v, byDay) {
		const afterMiss = (day) => {
			let miss = false;
			walkBack(v, day - 1, v.floor, (_, s) => {
				if (!isConsidered(s)) return true;
				miss = isMiss(s);
				return false;
			});
			return miss;
		};
		let count = 0;
		for (const [day, c] of byDay) if (c.status === "done" && day >= v.floor && day < v.today && scheduledOn(v, day) && afterMiss(day)) count++;
		if (todayCountsAsDone(v) && afterMiss(v.today)) count++;
		return count;
	}
	function canAnchorOf(h, days, threshold) {
		const kept = days.slice(0, upTo(threshold.window));
		const done = doneOf(kept);
		return {
			ok: done >= threshold.minDone && h.lifecycle === "active",
			done,
			needed: threshold.minDone,
			window: threshold.window,
			considered: kept.length
		};
	}
	/** `days` are the considered days walked back from today to the start date, at least the newest
	*  threshold.window of them. */
	function upgradeOf(h, today, days, threshold) {
		const level = currentLevel(h, today);
		const daysOnLevel = diffDays(today, level.from);
		const from = dayNumber(maxDateKey(h.startDate, level.from));
		const kept = days.filter((d) => d.day >= from).slice(0, upTo(threshold.window));
		const done = doneOf(kept);
		return {
			eligible: daysOnLevel >= threshold.minDaysOnLevel && kept.length >= threshold.window && done >= threshold.minDone && h.lifecycle === "active",
			done,
			window: threshold.window,
			daysOnLevel,
			considered: kept.length
		};
	}
	var RECENT_DAYS = 30;
	function canAnchor(h, checkIns, today, threshold, backfillDays) {
		const v = habitDays(h, today, backfillDays, checkIns);
		return canAnchorOf(h, consideredDays(v, upTo(threshold.window), v.floor), threshold);
	}
	/** `only` limits the index to one habit, for a caller that asks about that one. */
	function indexCheckIns(checkIns, only) {
		const byHabit = /* @__PURE__ */ new Map();
		const reps = /* @__PURE__ */ new Map();
		for (const key of Object.keys(checkIns)) {
			const c = checkIns[key];
			if (!c) continue;
			if (c.status === "done" && (only === void 0 || c.habitId === only)) reps.set(c.habitId, (reps.get(c.habitId) ?? 0) + 1);
			const bar = key.lastIndexOf("|");
			if (bar < 0) continue;
			if (only !== void 0 && (bar !== only.length || !key.startsWith(only))) continue;
			const day = dayNumber(key, bar + 1);
			if (Number.isNaN(day)) continue;
			const habitId = only ?? key.slice(0, bar);
			let days = byHabit.get(habitId);
			if (!days) byHabit.set(habitId, days = /* @__PURE__ */ new Map());
			days.set(day, c);
		}
		return {
			byHabit,
			reps
		};
	}
	/** Every number habitStats gives, from one HabitDays: the considered days are walked once for recent,
	*  canAnchor and upgrade together. */
	function statsOf(data, h, today, byDay, reps) {
		const { backfillDays, anchorThreshold, upgradeThreshold } = data.settings;
		const { checkIns } = data;
		const v = habitDays(h, today, backfillDays, byDay);
		const state = rhythmOf(v);
		const days = consideredDays(v, Math.max(upTo(RECENT_DAYS), upTo(anchorThreshold.window), upTo(upgradeThreshold.window)), v.floor);
		const latest = days.slice(0, upTo(RECENT_DAYS));
		const upgrade = upgradeOf(h, today, days, upgradeThreshold);
		const recentFeel = recentFeels(h, checkIns, today);
		const signal = feelSignal(recentFeel);
		const feel = signal === void 0 ? { recent: recentFeel } : {
			recent: recentFeel,
			signal
		};
		return {
			today: todayState(h, checkIns, today),
			rhythm: state,
			totalReps: reps,
			recent: {
				done: doneOf(latest),
				scheduled: latest.length
			},
			recoveries: recoveriesOf(v, byDay),
			canAnchor: canAnchorOf(h, days, anchorThreshold),
			upgrade,
			feel,
			advice: levelAdvice(h, {
				rhythm: state,
				upgrade,
				feel
			}, upgradeThreshold)
		};
	}
	/** habitStats for any habit of one document on one day. The check-ins are grouped by habit on the first
	*  ask, and each habit's stats are kept once worked out, so a whole day costs about the size of the
	*  document. Build one per (document, today): what it keeps goes stale once either changes. */
	function habitStatsFor(data, today) {
		let index;
		const kept = /* @__PURE__ */ new Map();
		return (h) => {
			let stats = kept.get(h);
			if (!stats) {
				index ??= indexCheckIns(data.checkIns);
				stats = statsOf(data, h, today, index.byHabit.get(h.id) ?? NO_CHECK_INS, index.reps.get(h.id) ?? 0);
				kept.set(h, stats);
			}
			return stats;
		};
	}
	// src/domain/away.ts
	/** `pauses` with [from, to) added: overlapping and touching closed pauses join into one, so marking
	*  the same stretch twice changes nothing. An open pause stays last and is never joined. */
	function withPause(pauses, from, to) {
		const closed = pauses.filter((p) => p.to !== void 0);
		const open = pauses.filter((p) => p.to === void 0);
		const sorted = [...closed, {
			from,
			to
		}].sort((a, b) => a.from < b.from ? -1 : a.from > b.from ? 1 : 0);
		const merged = [];
		for (const p of sorted) {
			const last = merged.at(-1);
			if (last && p.from <= last.to) {
				if (p.to > last.to) merged[merged.length - 1] = {
					from: last.from,
					to: p.to
				};
			} else merged.push({ ...p });
		}
		return [...merged, ...open];
	}
	// src/domain/anchors.ts
	/** A habit's own duration when it anchors the next one: the two-minute version. */
	var HABIT_MINUTES = 2;
	var wrapMin = (m) => (m % 1440 + 1440) % 1440;
	/** Both undefined counts as the same (no anchor). */
	function sameRef(a, b) {
		if (!a || !b) return a === b;
		return a.type === b.type && a.id === b.id;
	}
	/** The entry at the root of the chain under `ref` (the entry itself for an entry ref). */
	function chainRoot(data, ref) {
		let cur = ref;
		const seen = /* @__PURE__ */ new Set();
		while (cur.type === "habit") {
			const h = data.habits[cur.id];
			if (!h || seen.has(h.id)) return void 0;
			seen.add(h.id);
			cur = h.anchor;
		}
		return data.entries[cur.id];
	}
	/** Entry label, or the anchor habit's current two-minute text on `today`. '' if unresolvable. */
	function anchorLabel(data, ref, today) {
		if (ref.type === "entry") return data.entries[ref.id]?.label ?? "";
		const h = data.habits[ref.id];
		return h ? currentLevel(h, today).text : "";
	}
	function anchorKindOf(data, ref) {
		return ref.type === "habit" ? "habit" : data.entries[ref.id]?.kind ?? "action";
	}
	/** Entry schedule, or the anchor habit's schedule on `today`. */
	function anchorScheduleOn(data, ref, today) {
		if (ref.type === "entry") return data.entries[ref.id]?.schedule ?? DAILY$1;
		const h = data.habits[ref.id];
		return h ? scheduleOn(h, today) : DAILY$1;
	}
	/** Entry location, or the anchor habit's own location (you are where you just did it). */
	function anchorLocation(data, ref) {
		const loc = (ref.type === "entry" ? data.entries[ref.id]?.location : data.habits[ref.id]?.location)?.trim();
		return loc ? loc : void 0;
	}
	function entryEnd(e) {
		return e?.timeMin === void 0 ? void 0 : wrapMin(e.timeMin + (e.durationMin ?? 0));
	}
	/** anchorEnd for any number of refs into one document. Each habit's end is worked out once and kept,
	*  so the ends of a whole day cost O(H) where separate anchorEnd calls cost O(H × chain depth). The
	*  chain is walked in a loop, not recursively, so no depth overflows the stack. Build one per document:
	*  the kept ends go stale once the document changes. */
	function anchorEnds(data) {
		const ends = /* @__PURE__ */ new Map();
		return (ref) => {
			const path = [];
			const onPath = /* @__PURE__ */ new Set();
			let base;
			let cur = ref;
			for (;;) {
				if (cur.type === "entry") {
					base = entryEnd(data.entries[cur.id]);
					break;
				}
				if (ends.has(cur.id)) {
					base = ends.get(cur.id);
					break;
				}
				const h = data.habits[cur.id];
				if (!h || onPath.has(h.id)) {
					base = void 0;
					break;
				}
				path.push(h.id);
				onPath.add(h.id);
				if (h.timeMin !== void 0) {
					base = h.timeMin;
					break;
				}
				cur = h.anchor;
			}
			let end = base;
			for (let i = path.length - 1; i >= 0; i--) {
				end = end === void 0 ? void 0 : wrapMin(end + HABIT_MINUTES);
				ends.set(path[i], end);
			}
			return end;
		};
	}
	/** entry: timeMin + (durationMin ?? 0); habit: effectiveTime(habit) + 2; undefined if unknown anywhere. */
	function anchorEnd(data, ref) {
		return anchorEnds(data)(ref);
	}
	var byStack = (a, b) => a.stackOrder - b.stackOrder || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
	/** Non-retired habits anchored directly to `ref`, by (stackOrder, createdAt). */
	function childrenOf(data, ref) {
		return Object.values(data.habits).filter((h) => h.lifecycle !== "retired" && sameRef(h.anchor, ref)).sort(byStack);
	}
	var refKey = (ref) => `${ref.type}:${ref.id}`;
	/** childrenOf for every ref at once, in one pass over the habits: walking a whole day with childrenOf
	*  rescans every habit at every node, which is O(H²). Refs without children are absent. */
	function childrenIndex(data) {
		const index = /* @__PURE__ */ new Map();
		for (const h of Object.values(data.habits)) {
			if (h.lifecycle === "retired") continue;
			const key = refKey(h.anchor);
			const kids = index.get(key);
			if (kids) kids.push(h);
			else index.set(key, [h]);
		}
		for (const kids of index.values()) kids.sort(byStack);
		return index;
	}
	var NO_HABITS = [];
	/** Largest stackOrder among the non-retired children of `ref` (0 when it has none). */
	function maxStackOrder(data, ref, exclude = /* @__PURE__ */ new Set()) {
		return childrenOf(data, ref).filter((h) => !exclude.has(h.id)).reduce((m, h) => Math.max(m, h.stackOrder), 0);
	}
	/** The sequence of the day view (SPEC §8.8 rule 1): active entries in order, each with its stack. */
	function dayStacks(data) {
		const index = childrenIndex(data);
		const kidsOf = (ref) => index.get(refKey(ref)) ?? NO_HABITS;
		const seen = /* @__PURE__ */ new Set();
		return sortedEntries(data.entries).map((entry) => {
			const habits = [];
			const stack = [{
				kids: kidsOf({
					type: "entry",
					id: entry.id
				}),
				next: 0
			}];
			for (let top = stack.at(-1); top; top = stack.at(-1)) {
				const h = top.kids[top.next++];
				if (!h) {
					stack.pop();
					continue;
				}
				if (seen.has(h.id)) continue;
				seen.add(h.id);
				habits.push(h);
				stack.push({
					kids: kidsOf({
						type: "habit",
						id: h.id
					}),
					next: 0
				});
			}
			return {
				entry,
				habits
			};
		});
	}
	/** Walk the anchor chain upward from `anchor`; true if `habitId` is reached. A chain that already
	*  loops (corrupted data) also counts as a cycle, so nothing new is attached to it. */
	function wouldCycle(data, habitId, anchor) {
		let cur = anchor;
		const seen = /* @__PURE__ */ new Set();
		while (cur.type === "habit") {
			if (cur.id === habitId || seen.has(cur.id)) return true;
			seen.add(cur.id);
			const h = data.habits[cur.id];
			if (!h) return false;
			cur = h.anchor;
		}
		return false;
	}
	/** Previous active entry in order, walking upward past entries with a live break plan (the wake
	*  entry if none is left). */
	function suggestReanchor(data, entryId) {
		const list = sortedEntries(data.entries);
		const i = list.findIndex((e) => e.id === entryId);
		const open = (e) => e.id !== entryId && !livePlanFor(data, e.id);
		return {
			type: "entry",
			id: ((i > 0 ? list.slice(0, i).findLast(open) : void 0) ?? wakeEntry(data.entries) ?? list.find(open) ?? list.find((e) => e.id !== entryId))?.id ?? entryId
		};
	}
	/** frequencyGap / anchorPaused / locationDiffers for an existing habit on `today`. */
	function issuesFor(data, h, today) {
		const issues = [];
		const { ok, gap } = covers(anchorScheduleOn(data, h.anchor, today), scheduleOn(h, today));
		if (!ok) issues.push({
			code: "frequencyGap",
			days: gap
		});
		if (h.anchor.type === "habit") {
			const a = data.habits[h.anchor.id];
			if (a && (a.lifecycle === "paused" || isPaused(a, today))) issues.push({ code: "anchorPaused" });
		}
		const loc = anchorLocation(data, h.anchor);
		if (loc && !samePlace(loc, h.location)) issues.push({
			code: "locationDiffers",
			anchorLocation: loc
		});
		return issues;
	}
	/** Throws unless `anchor` may carry habits: an active entry other than the sleep bookend and without
	*  a live break plan, or an active habit passing canAnchor. `movingIds` are habits about to be
	*  attached, which must not end up anchored to themselves or to anything stacked on them. */
	function assertAnchorTarget(data, anchor, today, movingIds = []) {
		if (anchor.type === "entry") {
			const e = data.entries[anchor.id];
			if (!e || e.archivedAt) throw new DomainError("NOT_FOUND", { anchor });
			if (e.role === "sleep") throw new DomainError("ANCHOR_NOT_ELIGIBLE", {
				anchor,
				reason: "sleep"
			});
			if (livePlanFor(data, e.id)) throw new DomainError("ANCHOR_NOT_ELIGIBLE", {
				anchor,
				reason: "breakPlan"
			});
			return;
		}
		const h = data.habits[anchor.id];
		if (!h || h.lifecycle === "retired") throw new DomainError("NOT_FOUND", { anchor });
		if (movingIds.some((id) => wouldCycle(data, id, anchor))) throw new DomainError("ANCHOR_CYCLE", { anchor });
		const root = chainRoot(data, anchor);
		if (!root || root.archivedAt) throw new DomainError("ANCHOR_NOT_ELIGIBLE", {
			anchor,
			reason: "orphan"
		});
		const { ok } = canAnchor(h, data.checkIns, today, data.settings.anchorThreshold, data.settings.backfillDays);
		if (!ok) throw new DomainError("ANCHOR_NOT_ELIGIBLE", {
			anchor,
			reason: "notConsistent"
		});
	}
	// src/domain/draft.ts
	var activeIdentities = (data) => Object.values(data.identities).filter((i) => !i.archivedAt).sort((a, b) => a.order - b.order);
	var filled = (s) => {
		const t = s?.trim();
		return t ? t : void 0;
	};
	function hasIdentity(draft, data) {
		const id = draft.identity;
		if (!id) return false;
		if ("existingId" in id) {
			if (!data) return !!id.existingId;
			const ident = data.identities[id.existingId];
			return !!ident && !ident.archivedAt;
		}
		return !!filled(id.statement);
	}
	/** The anchor still exists: an active entry, or a habit that has not been retired. */
	function anchorResolves(data, ref) {
		if (!ref) return false;
		if (ref.type === "entry") return !!data.entries[ref.id] && !data.entries[ref.id]?.archivedAt;
		const h = data.habits[ref.id];
		return !!h && h.lifecycle !== "retired";
	}
	/** The first missing field the step needs, in the order the step asks for them. */
	function missingFor(step, draft, data) {
		const entryAnchor = draft.anchor?.type === "entry" ? data.entries[draft.anchor.id] : void 0;
		const anchorOk = anchorResolves(data, draft.anchor) && entryAnchor?.role !== "sleep" && !(entryAnchor && livePlanFor(data, entryAnchor.id));
		return {
			identity: [["identity", hasIdentity(draft, data)]],
			behavior: [["behavior", !!filled(draft.behavior)]],
			tiny: [["twoMinute", !!filled(draft.twoMinute)]],
			anchor: [["anchor", anchorOk], ["location", !!filled(draft.location)]],
			review: [
				["identity", hasIdentity(draft, data)],
				["behavior", !!filled(draft.behavior)],
				["twoMinute", !!filled(draft.twoMinute)],
				["anchor", anchorOk],
				["location", !!filled(draft.location)]
			]
		}[step].find(([, ok]) => !ok)?.[0];
	}
	/** identity, behavior, twoMinute, anchor, location and schedule are all present. */
	function canCommit(draft) {
		return hasIdentity(draft) && !!filled(draft.behavior) && !!filled(draft.twoMinute) && !!draft.anchor && !!filled(draft.location) && !!draft.schedule;
	}
	/** First day of a new habit: tomorrow when today's cue (the anchor's end) has already passed. */
	function draftStartDate(draft, data, today, nowMin) {
		return startDateFor(draft.anchor ? anchorEnd(data, draft.anchor) : void 0, nowMin, today, data.settings.dayStartMin);
	}
	/** Trims every lever text and drops the empty ones. */
	function cleanLaws(laws) {
		const out = {};
		const motive = filled(laws.motive);
		if (motive) out.motive = motive;
		const cue = filled(laws.obvious?.cue);
		if (cue) out.obvious = {
			cue,
			...laws.obvious?.taskId ? { taskId: laws.obvious.taskId } : {}
		};
		const a = laws.attractive;
		if (a?.kind === "bundle" && filled(a.wanted)) out.attractive = {
			kind: "bundle",
			wanted: a.wanted.trim()
		};
		if (a?.kind === "reframe" && filled(a.text)) out.attractive = {
			kind: "reframe",
			text: a.text.trim()
		};
		const prep = filled(laws.easy?.prep);
		if (prep) {
			const { attachToEntryId, taskId } = laws.easy ?? {};
			out.easy = {
				prep,
				...attachToEntryId ? { attachToEntryId } : {},
				...taskId ? { taskId } : {}
			};
		}
		const reward = filled(laws.satisfying?.reward);
		if (reward) out.satisfying = { reward };
		return out;
	}
	/** The text a lever needs a one-time setup task for: the obvious cue, or an easy prep that is not
	*  attached to an earlier entry as a recurring prep line. */
	function taskTextFor(laws, lever) {
		if (lever === "obvious") return laws.obvious?.cue;
		return laws.easy && !laws.easy.attachToEntryId ? laws.easy.prep : void 0;
	}
	/** Links obvious/easy levers to their one-time tasks (SPEC §5 Flow B). A lever keeps its task while
	*  the text is unchanged or the task is not done yet (its text follows the edit); otherwise a new task
	*  is created. An unfinished task whose lever went away is removed; finished ones stay as history. */
	function syncLeverTasks(next, prev, ctx) {
		const laws = cleanLaws(next);
		let tasks = [...prev.tasks];
		for (const lever of ["obvious", "easy"]) {
			const prevId = prev.laws[lever]?.taskId;
			const wanted = taskTextFor(laws, lever);
			const linkedId = laws[lever]?.taskId ?? prevId;
			const linked = tasks.find((t) => t.id === linkedId);
			let taskId;
			if (wanted !== void 0) {
				if (linked && (!linked.doneAt || sameText(linked.text, wanted))) {
					taskId = linked.id;
					if (!linked.doneAt && linked.text !== wanted) tasks = tasks.map((t) => t.id === linked.id ? {
						...t,
						text: wanted
					} : t);
				} else {
					taskId = ctx.newId();
					tasks.push({
						id: taskId,
						text: wanted,
						lever,
						createdAt: ctx.now
					});
				}
			}
			const dropped = tasks.find((t) => t.id === prevId);
			if (dropped && dropped.id !== taskId && !dropped.doneAt) tasks = tasks.filter((t) => t.id !== dropped.id);
			const slot = laws[lever];
			if (slot) {
				if (taskId) slot.taskId = taskId;
				else delete slot.taskId;
			}
		}
		return {
			laws,
			tasks
		};
	}
	/** `laws` without an easy.attachToEntryId that no longer names an active entry (the entry was
	*  deleted after it was chosen). Through syncLeverTasks such a prep becomes a one-time task, as if
	*  no entry had been picked (SPEC §4 W-review "Dễ làm"). Returns `laws` itself when nothing is stale. */
	function dropStalePrep(data, laws) {
		const easy = laws.easy;
		const id = easy?.attachToEntryId;
		if (!easy || id === void 0 || anchorResolves(data, {
			type: "entry",
			id
		})) return laws;
		const rest = { ...easy };
		delete rest.attachToEntryId;
		return {
			...laws,
			easy: rest
		};
	}
	var isMinute$1 = (m) => Number.isInteger(m) && m >= 0 && m < 1440;
	/** Builds the habit (startDate via startDateFor, stackOrder after siblings, first level + schedule,
	*  tasks from obvious/easy), the new identity if needed, and the anchor-entry patch (oftenRushed).
	*  A prep attached to an entry that is gone becomes a one-time task (dropStalePrep), never an error.
	*  A typed statement equal to an active identity's reuses that identity instead of splitting votes. */
	function draftToHabit(draft, data, ctx, opts = {}) {
		const { anchor, identity } = draft;
		const behavior = filled(draft.behavior);
		const twoMinute = filled(draft.twoMinute);
		const location = filled(draft.location);
		const schedule = draft.schedule && normalizeSchedule(scheduleDays(draft.schedule));
		if (!anchor || !identity || !behavior || !twoMinute || !location || !schedule) throw new DomainError("DRAFT_INCOMPLETE", { missing: missingFor("review", draft, data) });
		if (draft.timeMin !== void 0 && !isMinute$1(draft.timeMin)) throw new DomainError("INVALID_INPUT", { timeMin: draft.timeMin });
		assertAnchorTarget(data, anchor, ctx.today);
		let identityId;
		let newIdentity;
		if ("existingId" in identity) {
			const existing = data.identities[identity.existingId];
			if (!existing) throw new DomainError("NOT_FOUND", { identityId: identity.existingId });
			if (existing.archivedAt) throw new DomainError("INVALID_INPUT", {
				identityId: existing.id,
				reason: "archived"
			});
			identityId = existing.id;
		} else {
			const statement = filled(identity.statement);
			if (!statement) throw new DomainError("DRAFT_INCOMPLETE", { missing: "identity" });
			const same = activeIdentities(data).find((i) => sameText(i.statement, statement));
			if (same) identityId = same.id;
			else {
				const desiredOutcome = filled(identity.desiredOutcome);
				newIdentity = {
					id: ctx.newId(),
					statement,
					...desiredOutcome ? { desiredOutcome } : {},
					order: nextIdentityOrder(data),
					createdAt: ctx.now,
					updatedAt: ctx.now
				};
				identityId = newIdentity.id;
			}
		}
		const id = opts.habitId ?? ctx.newId();
		const startDate = draftStartDate(draft, data, ctx.today, ctx.nowMin);
		const { laws, tasks } = syncLeverTasks(dropStalePrep(data, draft.laws), {
			laws: {},
			tasks: []
		}, ctx);
		const habit = {
			id,
			identityId,
			behavior,
			levels: [{
				from: startDate,
				text: twoMinute,
				reason: "start"
			}],
			schedules: [{
				from: startDate,
				value: schedule
			}],
			startDate,
			anchor,
			stackOrder: maxStackOrder(data, anchor) + 1,
			location,
			...draft.timeMin === void 0 ? {} : { timeMin: draft.timeMin },
			laws,
			tasks,
			lifecycle: "active",
			pauses: [],
			createdAt: ctx.now,
			updatedAt: ctx.now
		};
		const entryPatch = draft.anchorRushed && anchor.type === "entry" ? {
			id: anchor.id,
			patch: { oftenRushed: true }
		} : void 0;
		return {
			habit,
			...newIdentity ? { newIdentity } : {},
			...entryPatch ? { entryPatch } : {}
		};
	}
	/** Order value for a new identity: after every existing one, archived included. */
	function nextIdentityOrder(data) {
		return Object.values(data.identities).reduce((m, i) => Math.max(m, i.order), 0) + 1;
	}
	// src/domain/scorecardRuns.ts
	var compareText$1 = (a, b) => a < b ? -1 : a > b ? 1 : 0;
	/** Ascending by `at`, then id. */
	function runsInOrder(data) {
		return Object.values(data.scorecardRuns).sort((a, b) => compareText$1(a.at, b.at) || compareText$1(a.id, b.id));
	}
	function latestRun(data) {
		return runsInOrder(data).at(-1);
	}
	/** sortedEntries(data.entries) (non-archived, bookends included) as { id, label, rating, role? }. */
	function snapshotEntries(data) {
		return sortedEntries(data.entries).map((e) => ({
			id: e.id,
			label: e.label,
			rating: e.rating,
			...e.role ? { role: e.role } : {}
		}));
	}
	// src/domain/votes.ts
	function doneCheckIns(data) {
		const out = [];
		for (const [key, c] of Object.entries(data.checkIns)) if (c.status === "done") out.push([key, c]);
		return out;
	}
	var identityOf$1 = (data, c) => data.habits[c.habitId]?.identityId;
	var compare = (a, b) => a < b ? -1 : a > b ? 1 : 0;
	/** Non-retired habits in the order the day shows them: each active entry, then its chain
	*  depth-first by (stackOrder, createdAt). Habits whose chain does not reach an active entry
	*  come last, by createdAt. */
	function habitsInDayOrder(data) {
		const out = dayStacks(data).flatMap((d) => d.habits);
		const shown = new Set(out.map((h) => h.id));
		const unreached = Object.values(data.habits).filter((h) => h.lifecycle !== "retired" && !shown.has(h.id)).sort((a, b) => compare(a.createdAt, b.createdAt) || a.stackOrder - b.stackOrder || compare(a.id, b.id));
		return [...out, ...unreached];
	}
	/** All identities (archived too) by order, with their non-retired habits in timeline order. One pass
	*  over the check-ins for every identity's numbers, not three per identity. */
	function identitySummaries(data, today) {
		const habitsOf = /* @__PURE__ */ new Map();
		for (const h of habitsInDayOrder(data)) {
			const list = habitsOf.get(h.identityId);
			if (list) list.push(h);
			else habitsOf.set(h.identityId, [h]);
		}
		const counts = /* @__PURE__ */ new Map();
		const after7 = addDays(today, -7);
		const after30 = addDays(today, -30);
		for (const [, c] of doneCheckIns(data)) {
			const id = identityOf$1(data, c);
			if (id === void 0) continue;
			let n = counts.get(id);
			if (!n) counts.set(id, n = {
				total: 0,
				p7: 0,
				p30: 0
			});
			n.total++;
			if (c.date <= today && c.date > after7) n.p7++;
			if (c.date <= today && c.date > after30) n.p30++;
		}
		return Object.values(data.identities).sort((a, b) => a.order - b.order || compare(a.createdAt, b.createdAt) || compare(a.id, b.id)).map((identity) => ({
			identity,
			habits: habitsOf.get(identity.id) ?? [],
			...counts.get(identity.id) ?? {
				total: 0,
				p7: 0,
				p30: 0
			}
		}));
	}
	/** A note as stored: trimmed, at most REVIEW_TEXT_MAX characters (code points, so an emoji is never
	*  cut in half), undefined when empty. Shared by recordWeeklyReview and the validator. */
	function reviewNote(s) {
		const t = Array.from(s.trim()).slice(0, 200).join("").trimEnd();
		return t === "" ? void 0 : t;
	}
	/** A real Monday DateKey: the only way a week is named. */
	var isMondayKey = (s) => isDateKey(s) && weekStart(s) === s;
	/** The week R1 is about: this week on a logical Sunday (weekStart(today)), otherwise last week
	*  (addDays(weekStart(today), −7)). */
	function reviewWeek(today) {
		return weekdayOf(today) === 0 ? weekStart(today) : addDays(weekStart(today), -7);
	}
	/** Onboarding done, and a non-retired habit or a live plan with startDate <= addDays(week, 4). */
	function isReviewable(data, week) {
		if (data.progress.onboardingStep !== "done") return false;
		const lastStart = addDays(week, 4);
		return Object.values(data.habits).some((h) => h.lifecycle !== "retired" && h.startDate <= lastStart) || Object.values(data.breakPlans).some((p) => isLive(p) && p.startDate <= lastStart);
	}
	// src/domain/reflectCommands.ts
	var reflectCommands_exports = /* @__PURE__ */ __exportAll({
		dismissWeeklyReview: () => dismissWeeklyReview,
		recordScorecardRun: () => recordScorecardRun,
		recordWeeklyReview: () => recordWeeklyReview,
		setFeel: () => setFeel
	});
	var invalid$1 = (reason) => new DomainError("INVALID_INPUT", { reason });
	/** The loggable day's check-in must be done. Same value -> no-op.
	*  NOT_FOUND {habitId}; DATE_NOT_LOGGABLE; INVALID_INPUT {reason: 'notDone'} or {reason: 'feel'}. */
	var setFeel = (data, input, ctx) => {
		const { habitId, date, feel } = input;
		if (!data.habits[habitId]) throw new DomainError("NOT_FOUND", { habitId });
		if (!isDateKey(date) || !isLoggable(date, ctx.today, data.settings.backfillDays)) throw new DomainError("DATE_NOT_LOGGABLE", {
			date,
			today: ctx.today
		});
		if (feel !== null && !FEELS.includes(feel)) throw invalid$1("feel");
		const c = getCheckIn(data.checkIns, habitId, date);
		if (c?.status !== "done") throw invalid$1("notDone");
		if ((c.feel ?? null) === feel) return data;
		const next = { ...c };
		if (feel === null) delete next.feel;
		else next.feel = feel;
		return {
			...data,
			checkIns: {
				...data.checkIns,
				[checkInKey(habitId, date)]: next
			}
		};
	};
	var NOTE_FIELDS = [
		"helped",
		"hard",
		"next"
	];
	/** Upserts weeklyReviews[week] with at = ctx.now.
	*  INVALID_INPUT {reason: 'week'} when week is not a Monday or is after reviewWeek(today);
	*  INVALID_INPUT {reason: 'notReviewable'} when no record exists and week is neither the reviewable
	*  review week of today nor that of yesterday. Saving the same notes again is a no-op, so `at` stays
	*  the last real save. */
	var recordWeeklyReview = (data, input, ctx) => {
		const { week } = input;
		const current = reviewWeek(ctx.today);
		if (!isMondayKey(week) || week > current) throw invalid$1("week");
		const saved = data.weeklyReviews[week];
		const open = week === current || week === reviewWeek(addDays(ctx.today, -1));
		if (!saved && (!open || !isReviewable(data, week))) throw invalid$1("notReviewable");
		const next = {
			week,
			at: ctx.now
		};
		for (const field of NOTE_FIELDS) {
			const given = input[field];
			const text = given === void 0 ? saved?.[field] : reviewNote(given);
			if (text !== void 0) next[field] = text;
		}
		if (saved && NOTE_FIELDS.every((f) => saved[f] === next[f])) return data;
		return {
			...data,
			weeklyReviews: {
				...data.weeklyReviews,
				[week]: next
			}
		};
	};
	/** progress.reviewDismissedWeek = week (no-op when equal). INVALID_INPUT {reason: 'week'} when not a Monday. */
	var dismissWeeklyReview = (data, { week }) => {
		if (!isMondayKey(week)) throw invalid$1("week");
		if (data.progress.reviewDismissedWeek === week) return data;
		return {
			...data,
			progress: {
				...data.progress,
				reviewDismissedWeek: week
			}
		};
	};
	/** Snapshots the current day: kind 'baseline' when no run exists, else 'rerun'; on = ctx.today,
	*  at = ctx.now, id = ctx.newId(). A latest 'rerun' recorded today is replaced in place and keeps its
	*  id, so callers read the id back with latestRun(next).id. INVALID_INPUT {reason: 'empty'} when there
	*  is no non-bookend entry. */
	var recordScorecardRun = (data, _input, ctx) => {
		const entries = snapshotEntries(data);
		if (!entries.some((e) => e.role === void 0)) throw invalid$1("empty");
		const latest = latestRun(data);
		const run = latest?.kind === "rerun" && latest.on === ctx.today ? {
			...latest,
			at: ctx.now,
			entries
		} : {
			id: ctx.newId(),
			kind: latest ? "rerun" : "baseline",
			on: ctx.today,
			at: ctx.now,
			entries
		};
		return {
			...data,
			scorecardRuns: {
				...data.scorecardRuns,
				[run.id]: run
			}
		};
	};
	// src/domain/commands.ts
	var commands_exports = /* @__PURE__ */ __exportAll({
		ackRhythm: () => ackRhythm,
		ackSlipCheck: () => ackSlipCheck,
		addEntry: () => addEntry,
		addPlanTask: () => addPlanTask,
		addTask: () => addTask,
		answerReminderAsk: () => answerReminderAsk,
		appendUnder: () => appendUnder,
		archiveEntry: () => archiveEntry,
		archiveIdentity: () => archiveIdentity,
		changeSchedule: () => changeSchedule,
		clearDay: () => clearDay,
		clearSlip: () => clearSlip,
		completeOnboarding: () => completeOnboarding,
		completePlanTask: () => completePlanTask,
		completeTask: () => completeTask,
		createBookends: () => createBookends,
		createBreakPlan: () => createBreakPlan,
		createHabitFromDraft: () => createHabitFromDraft,
		declineAway: () => declineAway,
		dismissBackfill: () => dismissBackfill,
		dismissBackupReminder: () => dismissBackupReminder,
		dismissWeeklyReview: () => dismissWeeklyReview,
		editCurrentLevel: () => editCurrentLevel,
		endBreakPlan: () => endBreakPlan,
		finishListing: () => finishListing,
		finishRating: () => finishRating,
		levelUpHabit: () => levelUpHabit,
		logAvoided: () => logAvoided,
		logDay: () => logDay,
		logSlip: () => logSlip,
		markAway: () => markAway,
		markExported: () => markExported,
		moveChildren: () => moveChildren,
		moveEntry: () => moveEntry,
		pauseHabit: () => pauseHabit,
		placeEntryByTime: () => placeEntryByTime,
		rateEntry: () => rateEntry,
		reanchorHabit: () => reanchorHabit,
		recordPlanReview: () => recordPlanReview,
		recordScorecardRun: () => recordScorecardRun,
		recordWeeklyReview: () => recordWeeklyReview,
		removePlanTask: () => removePlanTask,
		restoreIdentity: () => restoreIdentity,
		resumeHabit: () => resumeHabit,
		retireHabit: () => retireHabit,
		setFeel: () => setFeel,
		setOnboardingStep: () => setOnboardingStep,
		setSize: () => setSize,
		shrinkHabit: () => shrinkHabit,
		snoozePlanReview: () => snoozePlanReview,
		uncompletePlanTask: () => uncompletePlanTask,
		uncompleteTask: () => uncompleteTask,
		unlogAvoided: () => unlogAvoided,
		updateBreakPlan: () => updateBreakPlan,
		updateEntry: () => updateEntry,
		updateHabit: () => updateHabit,
		updateSettings: () => updateSettings,
		upsertIdentity: () => upsertIdentity
	});
	var invalid = (detail) => new DomainError("INVALID_INPUT", detail);
	var isMinute = (m) => Number.isInteger(m) && m >= 0 && m < 1440;
	function requireText(s, field) {
		const t = typeof s === "string" ? storedText(s) : "";
		if (!t) throw invalid({ field });
		return t;
	}
	/** Stored text, or undefined for an empty one (which clears an optional field). */
	var optionalText = (s) => storedText(s) || void 0;
	/** Every lever text as it will be stored; task and entry ids, and a lever left out, are kept as they are. */
	function storedLaws(laws) {
		const { motive, obvious, attractive: a, easy, satisfying } = laws;
		return {
			...laws,
			...motive === void 0 ? {} : { motive: storedText(motive) },
			...obvious ? { obvious: {
				...obvious,
				cue: storedText(obvious.cue)
			} } : {},
			...a ? { attractive: a.kind === "bundle" ? {
				...a,
				wanted: storedText(a.wanted)
			} : {
				...a,
				text: storedText(a.text)
			} } : {},
			...easy ? { easy: {
				...easy,
				prep: storedText(easy.prep)
			} } : {},
			...satisfying ? { satisfying: {
				...satisfying,
				reward: storedText(satisfying.reward)
			} } : {}
		};
	}
	/** The draft with every text it stores as it will be stored. draftToHabit trims them again, which
	*  changes nothing, and still finds a field emptied here missing. */
	function storedDraft(draft) {
		const opt = (s) => s === void 0 ? void 0 : storedText(s);
		const id = draft.identity;
		return {
			...draft,
			identity: id && "statement" in id ? {
				statement: storedText(id.statement),
				desiredOutcome: opt(id.desiredOutcome)
			} : id,
			behavior: opt(draft.behavior),
			twoMinute: opt(draft.twoMinute),
			location: opt(draft.location),
			laws: storedLaws(draft.laws)
		};
	}
	function requireMinute(m, field) {
		if (!isMinute(m)) throw invalid({
			field,
			value: m
		});
		return m;
	}
	var SCHEDULE_KINDS = [
		"daily",
		"weekdays",
		"weekends",
		"custom"
	];
	var isWeekday = (d) => Number.isInteger(d) && d >= 0 && d <= 6;
	/** Canonical form (all 7 days -> daily, …); an empty or malformed custom schedule is rejected. */
	function requireSchedule(s) {
		if (typeof s !== "object" || s === null || !SCHEDULE_KINDS.includes(s.kind)) throw invalid({ schedule: s });
		const days = s.kind === "custom" ? s.days : [...scheduleDays(s)];
		if (!Array.isArray(days) || !days.every(isWeekday)) throw invalid({ schedule: s });
		const normal = normalizeSchedule(days);
		if (!normal) throw invalid({ schedule: s });
		return normal;
	}
	function activeEntry(data, id) {
		const e = own(data.entries, id);
		if (!e || e.archivedAt) throw new DomainError("NOT_FOUND", { entryId: id });
		return e;
	}
	function habitOf(data, id) {
		const h = own(data.habits, id);
		if (!h) throw new DomainError("NOT_FOUND", { habitId: id });
		return h;
	}
	/** A habit that can still change: retired habits are history. */
	function liveHabit(data, id) {
		const h = habitOf(data, id);
		if (h.lifecycle === "retired") throw invalid({
			habitId: id,
			reason: "retired"
		});
		return h;
	}
	function identityOf(data, id) {
		const i = own(data.identities, id);
		if (!i) throw new DomainError("NOT_FOUND", { identityId: id });
		return i;
	}
	var putEntries = (data, list) => ({
		...data,
		entries: {
			...data.entries,
			...Object.fromEntries(list.map((e) => [e.id, e]))
		}
	});
	var putHabits = (data, list) => ({
		...data,
		habits: {
			...data.habits,
			...Object.fromEntries(list.map((h) => [h.id, h]))
		}
	});
	var putIdentity = (data, i) => ({
		...data,
		identities: {
			...data.identities,
			[i.id]: i
		}
	});
	var putPlans = (data, list) => ({
		...data,
		breakPlans: {
			...data.breakPlans,
			...Object.fromEntries(list.map((p) => [p.id, p]))
		}
	});
	var patchProgress = (data, patch) => ({
		...data,
		progress: {
			...data.progress,
			...patch
		}
	});
	/** Re-anchors `movers` after the existing children of `target`, keeping their relative order.
	*  Returns the moved habits only; the caller writes them (putHabits). */
	function appendUnder(data, target, movers, now) {
		const base = maxStackOrder(data, target, new Set(movers.map((h) => h.id)));
		return [...movers].sort((a, b) => a.stackOrder - b.stackOrder || (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0)).map((h, i) => ({
			...h,
			anchor: target,
			stackOrder: base + 1 + i,
			updatedAt: now
		}));
	}
	/** Idempotent. "Thức dậy" role wake order 1000, "Đi ngủ" role sleep order 1_000_000, both daily, kind
	*  action. No time unless one is given: O2 asks for both before the day is told (SPEC §4 O2). */
	var createBookends = (data, input, ctx) => {
		const active = Object.values(data.entries).filter((e) => !e.archivedAt);
		const make = (role) => {
			const timeMin = role === "wake" ? input.wakeMin : input.sleepMin;
			return {
				id: ctx.newId(),
				order: role === "wake" ? WAKE_ORDER : SLEEP_ORDER,
				role,
				label: role === "wake" ? "Thức dậy" : "Đi ngủ",
				kind: "action",
				...timeMin === void 0 ? {} : { timeMin: requireMinute(timeMin, `${role}Min`) },
				schedule: { kind: "daily" },
				rating: null,
				createdAt: ctx.now,
				updatedAt: ctx.now
			};
		};
		const missing = ["wake", "sleep"].filter((role) => !active.some((e) => e.role === role));
		return missing.length === 0 ? data : putEntries(data, missing.map(make));
	};
	function requireDuration(d) {
		if (typeof d !== "number" || !Number.isFinite(d) || d < 0 || d >= 1440) throw invalid({ durationMin: d });
		return Math.round(d);
	}
	function requireKind(k) {
		if (k !== "action" && k !== "event") throw invalid({ kind: k });
		return k;
	}
	var addEntry = (data, input, ctx) => {
		const label = requireText(input.label, "label");
		if (input.afterId !== void 0) activeEntry(data, input.afterId);
		const id = input.id ?? ctx.newId();
		if (data.entries[id]) throw invalid({
			id,
			reason: "exists"
		});
		const { order, entries } = insertAfter(data.entries, input.afterId);
		const location = input.location === void 0 ? void 0 : optionalText(input.location);
		const entry = {
			id,
			order,
			label,
			kind: input.kind === void 0 ? "action" : requireKind(input.kind),
			...input.timeMin === void 0 ? {} : { timeMin: requireMinute(input.timeMin, "timeMin") },
			...input.durationMin === void 0 ? {} : { durationMin: requireDuration(input.durationMin) },
			...location ? { location } : {},
			schedule: input.schedule ? requireSchedule(input.schedule) : { kind: "daily" },
			rating: null,
			createdAt: ctx.now,
			updatedAt: ctx.now
		};
		return {
			...data,
			entries: {
				...entries,
				[id]: entry
			}
		};
	};
	function requireRating(r) {
		if (r !== null && r !== "+" && r !== "-" && r !== "=") throw invalid({ rating: r });
		return r;
	}
	/** A key present with value undefined clears that optional field. */
	var updateEntry = (data, { id, patch }, ctx) => {
		const next = {
			...activeEntry(data, id),
			updatedAt: ctx.now
		};
		if (patch.label !== void 0) next.label = requireText(patch.label, "label");
		if (patch.kind !== void 0) next.kind = requireKind(patch.kind);
		if (patch.schedule !== void 0) next.schedule = requireSchedule(patch.schedule);
		if (patch.rating !== void 0) next.rating = requireRating(patch.rating);
		if ("timeMin" in patch) {
			if (patch.timeMin === void 0) delete next.timeMin;
			else next.timeMin = requireMinute(patch.timeMin, "timeMin");
		}
		if ("durationMin" in patch) {
			if (patch.durationMin === void 0) delete next.durationMin;
			else next.durationMin = requireDuration(patch.durationMin);
		}
		if ("location" in patch) {
			const loc = patch.location === void 0 ? void 0 : optionalText(patch.location);
			if (loc) next.location = loc;
			else delete next.location;
		}
		if ("ratingNote" in patch) {
			const note = patch.ratingNote === void 0 ? void 0 : optionalText(patch.ratingNote);
			if (note) next.ratingNote = note;
			else delete next.ratingNote;
		}
		if ("oftenRushed" in patch) {
			if (patch.oftenRushed) next.oftenRushed = true;
			else delete next.oftenRushed;
		}
		if ("icon" in patch) {
			if (patch.icon === void 0) delete next.icon;
			else if (next.role || !isEntryIcon(patch.icon)) throw invalid({ icon: patch.icon });
			else next.icon = patch.icon;
		}
		return putEntries(data, [next]);
	};
	/** No-op for bookends; never moves across a bookend. Swaps order with the neighbour, so the
	*  entry's habit stack moves with it (position is derived from the anchor). */
	var moveEntry = (data, { id, dir }, ctx) => {
		const e = activeEntry(data, id);
		if (e.role) return data;
		const list = sortedEntries(data.entries);
		const i = list.findIndex((x) => x.id === id);
		const other = list[dir === "up" ? i - 1 : i + 1];
		if (!other || other.role) return data;
		return putEntries(data, [{
			...e,
			order: other.order,
			updatedAt: ctx.now
		}, {
			...other,
			order: e.order,
			updatedAt: ctx.now
		}]);
	};
	/** The "Chuyển" answer to the out-of-order prompt: runs placeByTime. */
	var placeEntryByTime = (data, { id }) => {
		const e = activeEntry(data, id);
		if (e.role || e.timeMin === void 0) return data;
		return {
			...data,
			entries: placeByTime(data.entries, id, data.settings.dayStartMin)
		};
	};
	/** An undefined note keeps the existing one; an empty note clears it. */
	var rateEntry = (data, input, ctx) => {
		const next = {
			...activeEntry(data, input.id),
			rating: requireRating(input.rating),
			updatedAt: ctx.now
		};
		if (input.note !== void 0) {
			const note = optionalText(input.note);
			if (note) next.ratingNote = note;
			else delete next.ratingNote;
		}
		return putEntries(data, [next]);
	};
	/** Throws ANCHOR_HAS_DEPENDENTS when non-retired habits hang off the entry and reanchorTo is absent.
	*  Bookends cannot be archived (INVALID_INPUT). Dependents move after the target's existing children,
	*  keeping their relative order; retired habits stay on the archived entry as history.
	*  Prep lines attached to the entry (laws.easy.attachToEntryId) move too, see movePreps.
	*  The entry's live break plan ends in the same command (SPEC §13.6), so one undo restores both. Plans
	*  that only use the entry as their cue are untouched: cueEntry falls back. */
	var archiveEntry = (data, { id, reanchorTo }, ctx) => {
		const e = activeEntry(data, id);
		if (e.role) throw invalid({
			entryId: id,
			reason: "bookend"
		});
		const dependents = childrenOf(data, {
			type: "entry",
			id
		});
		let next = putEntries(data, [{
			...e,
			archivedAt: ctx.now,
			updatedAt: ctx.now
		}]);
		if (dependents.length > 0) {
			if (!reanchorTo) throw new DomainError("ANCHOR_HAS_DEPENDENTS", {
				entryId: id,
				habitIds: dependents.map((h) => h.id)
			});
			if (reanchorTo.type === "entry" && reanchorTo.id === id) throw invalid({
				reanchorTo,
				reason: "same entry"
			});
			assertAnchorTarget(data, reanchorTo, ctx.today, dependents.map((h) => h.id));
			next = putHabits(next, appendUnder(next, reanchorTo, dependents, ctx.now));
		}
		next = movePreps(data, next, id, reanchorTo, ctx);
		const live = Object.values(data.breakPlans).filter((p) => p.entryId === id && isLive(p));
		return live.length === 0 ? next : putPlans(next, live.map((p) => endedPlan(p, ctx.now)));
	};
	/** "Chuyển" in the dependents block after a plan ends (SPEC §13.4 B1): the entry's direct non-retired
	*  habits move after the existing children of `to`, keeping their order, once assertAnchorTarget accepts
	*  `to` (NOT_FOUND, ANCHOR_NOT_ELIGIBLE, ANCHOR_CYCLE). Habits stacked on them move with them. A no-op
	*  when the entry has no such habits, or when `to` is the entry itself. */
	var moveChildren = (data, { entryId, to }, ctx) => {
		const e = activeEntry(data, entryId);
		const children = childrenOf(data, {
			type: "entry",
			id: e.id
		});
		if (children.length === 0 || sameRef(to, {
			type: "entry",
			id: e.id
		})) return data;
		assertAnchorTarget(data, to, ctx.today, children.map((h) => h.id));
		return putHabits(data, appendUnder(data, to, children, ctx.now));
	};
	/** After `entryId` was archived (`before` is the data just before), every live habit whose prep hung
	*  off it gets a new prep entry: the re-anchor target when it is an entry, else the entry just before
	*  the archived one (suggestReanchor), whichever first is still earlier in the day than the habit's
	*  own root entry (SPEC §4 W-review "an entry earlier in the day"). With neither, the prep becomes a
	*  one-time task, as when no entry was picked. Nothing is left pointing at the archived entry, so
	*  the prep line never silently disappears and later laws edits are not rejected. */
	function movePreps(before, next, entryId, reanchorTo, ctx) {
		const affected = Object.values(next.habits).filter((h) => h.lifecycle !== "retired" && h.laws.easy?.attachToEntryId === entryId);
		if (affected.length === 0) return next;
		const options = [reanchorTo?.type === "entry" ? reanchorTo.id : void 0, suggestReanchor(before, entryId).id];
		return putHabits(next, affected.map((h) => {
			const root = chainRoot(next, h.anchor);
			const target = options.find((t) => {
				const te = t === void 0 || t === entryId ? void 0 : next.entries[t];
				return !!te && !te.archivedAt && te.role !== "sleep" && (!root || te.order < root.order);
			});
			const easy = h.laws.easy;
			if (target !== void 0 && easy) return {
				...h,
				laws: {
					...h.laws,
					easy: {
						...easy,
						attachToEntryId: target
					}
				},
				updatedAt: ctx.now
			};
			const { laws, tasks } = syncLeverTasks(dropStalePrep(next, h.laws), h, ctx);
			return {
				...h,
				laws,
				tasks,
				updatedAt: ctx.now
			};
		}));
	}
	var finishListing = (data, _input, ctx) => patchProgress(data, { listedAt: ctx.now });
	/** Sets progress.ratedAt (finished or deferred). */
	var finishRating = (data, _input, ctx) => patchProgress(data, { ratedAt: ctx.now });
	var STEPS = [
		"welcome",
		"list",
		"identity",
		"rate",
		"summary",
		"done"
	];
	var setOnboardingStep = (data, { step }) => {
		if (!STEPS.includes(step)) throw invalid({ step });
		return data.progress.onboardingStep === step ? data : patchProgress(data, { onboardingStep: step });
	};
	/** Leaving O5: onboardingStep 'done' + firstHabitPromptAt (the first time only). The day as just rated
	*  becomes the baseline run (SPEC §14.6) when there is no run yet and the day has a non-bookend entry. */
	var completeOnboarding = (data, _input, ctx) => {
		const next = patchProgress(data, {
			onboardingStep: "done",
			firstHabitPromptAt: data.progress.firstHabitPromptAt ?? ctx.now
		});
		return Object.values(next.entries).some((e) => !e.archivedAt && !e.role) && Object.keys(next.scorecardRuns).length === 0 ? recordScorecardRun(next, {}, ctx) : next;
	};
	/** Without an id, a statement equal to an active identity's updates that identity instead of
	*  creating a duplicate (onboarding may submit the same statements again after "Quay lại").
	*  An undefined desiredOutcome keeps the existing one; an empty one clears it. */
	var upsertIdentity = (data, input, ctx) => {
		const statement = requireText(input.statement, "statement");
		const existing = input.id !== void 0 ? data.identities[input.id] : Object.values(data.identities).find((i) => !i.archivedAt && sameText(i.statement, statement));
		const outcome = input.desiredOutcome === void 0 ? void 0 : optionalText(input.desiredOutcome);
		if (existing) {
			const next = {
				...existing,
				statement,
				updatedAt: ctx.now
			};
			if (input.desiredOutcome !== void 0) {
				if (outcome) next.desiredOutcome = outcome;
				else delete next.desiredOutcome;
			}
			return putIdentity(data, next);
		}
		return putIdentity(data, {
			id: input.id ?? ctx.newId(),
			statement,
			...outcome ? { desiredOutcome: outcome } : {},
			order: nextIdentityOrder(data),
			createdAt: ctx.now,
			updatedAt: ctx.now
		});
	};
	/** Throws INVALID_INPUT while the identity has active or paused habits. */
	var archiveIdentity = (data, { id }, ctx) => {
		const ident = identityOf(data, id);
		const live = Object.values(data.habits).filter((h) => h.identityId === id && h.lifecycle !== "retired");
		if (live.length > 0) throw invalid({
			identityId: id,
			habitIds: live.map((h) => h.id)
		});
		if (ident.archivedAt) return data;
		return putIdentity(data, {
			...ident,
			archivedAt: ctx.now,
			updatedAt: ctx.now
		});
	};
	var restoreIdentity = (data, { id }, ctx) => {
		const ident = identityOf(data, id);
		if (!ident.archivedAt) return data;
		const next = {
			...ident,
			updatedAt: ctx.now
		};
		delete next.archivedAt;
		return putIdentity(data, next);
	};
	/** Throws DRAFT_INCOMPLETE unless canCommit(draft). Side effects per SPEC §5 Flow B "Commit side effects".
	*  A replacement habit (draft.breakPlanId naming a live plan) is linked as that plan's
	*  replacementHabitId; a missing or ended plan is ignored (SPEC §13.6). A replacement is one of the ways
	*  the two-slips check offers to adjust, so linking it also acks a due check. The ack waits for the
	*  commit, not the hand-off, because the wizard can still be abandoned. */
	var createHabitFromDraft = (data, input, ctx) => {
		const { id } = input;
		const draft = storedDraft(input.draft);
		if (draft.mode !== "create") throw invalid({ mode: draft.mode });
		if (!canCommit(draft)) throw new DomainError("DRAFT_INCOMPLETE");
		if (id !== void 0 && data.habits[id]) throw invalid({
			id,
			reason: "exists"
		});
		const { habit, newIdentity, entryPatch } = draftToHabit(draft, data, ctx, id === void 0 ? {} : { habitId: id });
		let next = putHabits(data, [habit]);
		if (newIdentity) next = putIdentity(next, newIdentity);
		if (entryPatch) {
			const entry = activeEntry(next, entryPatch.id);
			next = putEntries(next, [{
				...entry,
				...entryPatch.patch,
				updatedAt: ctx.now
			}]);
		}
		const plan = draft.breakPlanId === void 0 ? void 0 : next.breakPlans[draft.breakPlanId];
		if (plan && isLive(plan)) {
			const linked = {
				...plan,
				replacementHabitId: habit.id,
				updatedAt: ctx.now
			};
			const due = slipCheckDue(plan, next.entries[plan.entryId], ctx.today);
			next = putPlans(next, [due ? slipCheckAcked(linked, ctx.today) : linked]);
		}
		return next;
	};
	/** A laws patch replaces habit.laws wholesale; tasks for newly set obvious/easy are created as in draftToHabit.
	*  The prep entry goes through patchPrepEntry.
	*  `timeMin` present with undefined resets the habit to the anchor's time ("Theo việc gắn vào"), and
	*  `icon` present with undefined lets the row follow its text again. */
	var updateHabit = (data, { id, patch }, ctx) => {
		const next = {
			...liveHabit(data, id),
			updatedAt: ctx.now
		};
		if (patch.identityId !== void 0) {
			const ident = identityOf(data, patch.identityId);
			if (ident.archivedAt) throw invalid({
				identityId: ident.id,
				reason: "archived"
			});
			next.identityId = ident.id;
		}
		if (patch.behavior !== void 0) next.behavior = requireText(patch.behavior, "behavior");
		if (patch.location !== void 0) next.location = requireText(patch.location, "location");
		if ("timeMin" in patch) {
			if (patch.timeMin === void 0) delete next.timeMin;
			else next.timeMin = requireMinute(patch.timeMin, "timeMin");
		}
		if (patch.laws !== void 0) {
			const { laws, tasks } = syncLeverTasks(patchPrepEntry(data, storedLaws(patch.laws), next.laws), next, ctx);
			next.laws = laws;
			next.tasks = tasks;
		}
		if ("icon" in patch) {
			if (patch.icon === void 0) delete next.icon;
			else if (!isEntryIcon(patch.icon)) throw invalid({ icon: patch.icon });
			else next.icon = patch.icon;
		}
		return putHabits(data, [next]);
	};
	var isActiveEntry = (data, id) => id !== void 0 && !!data.entries[id] && !data.entries[id]?.archivedAt;
	/** The prep entry of a laws patch, checked against the stored laws. An unknown new id is INVALID_INPUT.
	*  An entry that is gone is not an error: the caller's copy of the laws predates the delete (an editor
	*  sends the whole laws object back), so the prep stays where archiveEntry moved it, or becomes a
	*  one-time task when it has no live entry. Rejecting it would block every other lever edit. */
	function patchPrepEntry(data, laws, stored) {
		const id = laws.easy?.attachToEntryId;
		const storedId = stored.easy?.attachToEntryId;
		if (!laws.easy || id === void 0 || isActiveEntry(data, id)) return laws;
		if (id !== storedId && !data.entries[id]) throw invalid({ attachToEntryId: id });
		if (!isActiveEntry(data, storedId)) return dropStalePrep(data, laws);
		return {
			...laws,
			easy: {
				...laws.easy,
				attachToEntryId: storedId
			}
		};
	}
	/** Changes the current level's text without creating a new level. */
	var editCurrentLevel = (data, { id, text }, ctx) => {
		const h = liveHabit(data, id);
		const t = requireText(text, "text");
		const levels = h.levels.map((l, i) => i === h.levels.length - 1 ? {
			...l,
			text: t
		} : l);
		return putHabits(data, [{
			...h,
			levels,
			updatedAt: ctx.now
		}]);
	};
	var SIZES = ["twoMinute", "more"];
	var REASONS = [
		"sick",
		"rest",
		"travel",
		"other"
	];
	function assertLoggable(data, date, today) {
		if (!isDateKey(date) || !isLoggable(date, today, data.settings.backfillDays)) throw new DomainError("DATE_NOT_LOGGABLE", {
			date,
			today
		});
	}
	/** Throws DATE_NOT_LOGGABLE outside isLoggable(date, today, backfillDays). Allowed on unscheduled days
	*  (bonus vote). Replaces any existing check-in for that day. Done over done keeps the day's feel and
	*  feelAsked (SPEC §14.6); every other replacement drops them with the old check-in. A done log with
	*  askFeel also sets progress.feelAskedOn = today, the one-ask-a-day mark. */
	var logDay = (data, input, ctx) => {
		const h = liveHabit(data, input.habitId);
		assertLoggable(data, input.date, ctx.today);
		const base = {
			habitId: h.id,
			date: input.date,
			loggedAt: ctx.now,
			tzOffsetMin: ctx.tzOffsetMin
		};
		let checkIn;
		switch (input.status) {
			case "done": {
				const size = input.size ?? "twoMinute";
				if (!SIZES.includes(size)) throw invalid({ size });
				const prev = getCheckIn(data.checkIns, h.id, input.date);
				const kept = prev?.status === "done" ? prev : void 0;
				checkIn = {
					...base,
					status: "done",
					size,
					...kept?.feel === void 0 ? {} : { feel: kept.feel },
					...input.askFeel || kept?.feelAsked ? { feelAsked: true } : {}
				};
				break;
			}
			case "skipped": {
				const reason = input.reason ?? "other";
				if (!REASONS.includes(reason)) throw invalid({ reason });
				checkIn = {
					...base,
					status: "skipped",
					reason
				};
				break;
			}
			case "missed":
				checkIn = {
					...base,
					status: "missed"
				};
				break;
			default: throw invalid({ status: input.status });
		}
		const next = {
			...data,
			checkIns: {
				...data.checkIns,
				[checkInKey(h.id, input.date)]: checkIn
			}
		};
		return input.status === "done" && input.askFeel && data.progress.feelAskedOn !== ctx.today ? patchProgress(next, { feelAskedOn: ctx.today }) : next;
	};
	/** "Chưa ghi": removes the day's check-in. Same window as logDay. */
	var clearDay = (data, { habitId, date }, ctx) => {
		habitOf(data, habitId);
		assertLoggable(data, date, ctx.today);
		const key = checkInKey(habitId, date);
		if (!data.checkIns[key]) return data;
		const checkIns = { ...data.checkIns };
		delete checkIns[key];
		return {
			...data,
			checkIns
		};
	};
	/** Only for an existing done check-in. The original loggedAt is kept, so the stroke keeps its place. */
	var setSize = (data, input, ctx) => {
		assertLoggable(data, input.date, ctx.today);
		const c = getCheckIn(data.checkIns, input.habitId, input.date);
		if (c?.status !== "done") throw invalid({
			habitId: input.habitId,
			date: input.date,
			reason: "not done"
		});
		if (!SIZES.includes(input.size)) throw invalid({ size: input.size });
		if (c.size === input.size) return data;
		return {
			...data,
			checkIns: {
				...data.checkIns,
				[checkInKey(c.habitId, c.date)]: {
					...c,
					size: input.size
				}
			}
		};
	};
	/** Effective-dated append from `today`. An entry already starting today (or later, for a habit that
	*  starts tomorrow) is replaced in place, so the list stays ascending and its first `from` stays the
	*  start date. */
	function appendDated(list, today, make) {
		const last = list.at(-1);
		if (last && last.from >= today) return [...list.slice(0, -1), make(last.from, last)];
		return [...list, make(today)];
	}
	/** Today's feel was about the old bar: dropping it (and feelAsked) keeps it out of the new level's
	*  advice and lets the next check-off ask again. Same command, so one undo restores both. */
	function clearTodayFeel(data, habitId, today) {
		const c = getCheckIn(data.checkIns, habitId, today);
		if (c?.status !== "done" || c.feel === void 0 && !c.feelAsked) return data;
		const next = { ...c };
		delete next.feel;
		delete next.feelAsked;
		return {
			...data,
			checkIns: {
				...data.checkIns,
				[checkInKey(habitId, today)]: next
			}
		};
	}
	function appendLevel(reason) {
		return (data, { id, text }, ctx) => {
			const h = liveHabit(data, id);
			const t = requireText(text, "text");
			const levels = appendDated(h.levels, ctx.today, (from, replaced) => ({
				from,
				text: t,
				reason: replaced?.reason === "start" ? "start" : reason
			}));
			return clearTodayFeel(putHabits(data, [{
				...h,
				levels,
				updatedAt: ctx.now
			}]), h.id, ctx.today);
		};
	}
	/** Append a HabitLevel from today (a same-day repeat replaces the last level), and clear today's feel. */
	var shrinkHabit = appendLevel("shrink");
	var levelUpHabit = appendLevel("upgrade");
	/** Append Dated<Schedule> from today, replacing a same-day entry. Past days keep their schedule. */
	var changeSchedule = (data, input, ctx) => {
		const h = liveHabit(data, input.id);
		const value = requireSchedule(input.schedule);
		const latest = h.schedules.at(-1);
		if (latest && sameSchedule(latest.value, value)) return data;
		let schedules = appendDated(h.schedules, ctx.today, (from) => ({
			from,
			value
		}));
		const [before, last] = schedules.slice(-2);
		if (schedules.length > 1 && before && last && sameSchedule(before.value, last.value)) schedules = schedules.slice(0, -1);
		return putHabits(data, [{
			...h,
			schedules,
			updatedAt: ctx.now
		}]);
	};
	/** Rejects cycles (ANCHOR_CYCLE) and habit anchors failing canAnchor (ANCHOR_NOT_ELIGIBLE). Appends after
	*  the target's children; the habits stacked on this one move with it. */
	var reanchorHabit = (data, { id, anchor }, ctx) => {
		const h = liveHabit(data, id);
		if (sameRef(h.anchor, anchor)) return data;
		assertAnchorTarget(data, anchor, ctx.today, [h.id]);
		return putHabits(data, appendUnder(data, anchor, [h], ctx.now));
	};
	var pauseHabit = (data, { id }, ctx) => {
		const h = liveHabit(data, id);
		if (h.lifecycle === "paused") return data;
		const last = h.pauses.at(-1);
		const pauses = last && last.to === ctx.today ? [...h.pauses.slice(0, -1), { from: last.from }] : [...h.pauses, { from: ctx.today }];
		return putHabits(data, [{
			...h,
			lifecycle: "paused",
			pauses,
			updatedAt: ctx.now
		}]);
	};
	var resumeHabit = (data, { id }, ctx) => {
		const h = liveHabit(data, id);
		if (h.lifecycle !== "paused") return data;
		const pauses = h.pauses.map((p) => p.to === void 0 ? {
			from: p.from,
			to: ctx.today
		} : p).filter((p) => p.to === void 0 || p.from < p.to);
		return putHabits(data, [{
			...h,
			lifecycle: "active",
			pauses,
			updatedAt: ctx.now
		}]);
	};
	/** Lifts direct children to the retired habit's own anchor, after its siblings. Check-ins stay, so
	*  its votes are kept. */
	var retireHabit = (data, { id }, ctx) => {
		const h = habitOf(data, id);
		if (h.lifecycle === "retired") return data;
		const children = childrenOf(data, {
			type: "habit",
			id
		});
		const next = putHabits(data, [{
			...h,
			lifecycle: "retired",
			retiredAt: ctx.now,
			updatedAt: ctx.now
		}]);
		return putHabits(next, appendUnder(next, h.anchor, children, ctx.now));
	};
	function patchTask(data, habitId, taskId, change, now) {
		const h = habitOf(data, habitId);
		const task = h.tasks.find((t) => t.id === taskId);
		if (!task) throw new DomainError("NOT_FOUND", {
			habitId,
			taskId
		});
		const changed = change(task);
		if (!changed) return data;
		return putHabits(data, [{
			...h,
			tasks: h.tasks.map((t) => t.id === taskId ? changed : t),
			updatedAt: now
		}]);
	}
	var addTask = (data, input, ctx) => {
		const h = liveHabit(data, input.habitId);
		if (input.lever !== "obvious" && input.lever !== "easy") throw invalid({ lever: input.lever });
		const task = {
			id: input.id ?? ctx.newId(),
			text: requireText(input.text, "text"),
			lever: input.lever,
			createdAt: ctx.now
		};
		if (h.tasks.some((t) => t.id === task.id)) throw invalid({
			taskId: task.id,
			reason: "exists"
		});
		return putHabits(data, [{
			...h,
			tasks: [...h.tasks, task],
			updatedAt: ctx.now
		}]);
	};
	var completeTask = (data, { habitId, taskId }, ctx) => patchTask(data, habitId, taskId, (t) => t.doneAt ? null : {
		...t,
		doneAt: ctx.now
	}, ctx.now);
	var uncompleteTask = (data, { habitId, taskId }, ctx) => patchTask(data, habitId, taskId, (t) => {
		if (!t.doneAt) return null;
		const next = { ...t };
		delete next.doneAt;
		return next;
	}, ctx.now);
	/** "Giữ nguyên, hôm nay tôi làm": hides the missed-twice block for today. */
	var ackRhythm = (data, { habitId }, ctx) => {
		habitOf(data, habitId);
		return patchProgress(data, { rhythmAck: {
			...data.progress.rhythmAck,
			[habitId]: ctx.today
		} });
	};
	var dismissBackfill = (data, _input, ctx) => patchProgress(data, { backfillDismissedOn: ctx.today });
	/** "Tôi đi vắng" (SPEC §4 T1 "Away"): [from, to) becomes a past pause of every habit that is not
	*  retired, from its start date at the earliest. A paused day counts neither as done nor as missed, so
	*  nothing in the stretch is asked about again and the rhythm walks past it. Check-ins are left alone.
	*  A habit paused now gets the part of the stretch before its open pause began. */
	var markAway = (data, { from, to }, ctx) => {
		if (!isDateKey(from) || !isDateKey(to) || from >= to || to > ctx.today) throw invalid({
			from,
			to
		});
		const changed = [];
		for (const h of Object.values(data.habits)) {
			if (h.lifecycle === "retired") continue;
			const start = from < h.startDate ? h.startDate : from;
			const open = h.pauses.find((p) => p.to === void 0)?.from;
			const end = open !== void 0 && open < to ? open : to;
			if (start >= end) continue;
			changed.push({
				...h,
				pauses: withPause(h.pauses, start, end),
				updatedAt: ctx.now
			});
		}
		return putHabits(data, changed);
	};
	/** "Ghi từng ngày" on the away card: the per-day card instead, for the rest of today. */
	var declineAway = (data, _input, ctx) => patchProgress(data, { awayDeclinedOn: ctx.today });
	/** Either answer to the one-time reminder card on Ngày (SPEC §4 T1 "Reminder card"). */
	var answerReminderAsk = (data, _input, ctx) => patchProgress(data, { reminderAskedOn: ctx.today });
	var dismissBackupReminder = (data, _input, ctx) => patchProgress(data, { backupReminderDismissedOn: ctx.today });
	var markExported = (data, _input, ctx) => patchProgress(data, { lastExportAt: ctx.now });
	var isCount = (n, min = 0) => Number.isInteger(n) && n >= min;
	function validThreshold(t, withDays) {
		if (typeof t !== "object" || t === null) return false;
		const { window, minDone, minDaysOnLevel } = t;
		return isCount(window, 1) && isCount(minDone) && minDone <= window && (!withDays || isCount(minDaysOnLevel));
	}
	/** Validates every given value; keys with an undefined value are ignored. */
	var updateSettings = (data, input) => {
		const next = { ...data.settings };
		const s = input;
		if (s.dayStartMin !== void 0) next.dayStartMin = requireMinute(s.dayStartMin, "dayStartMin");
		if (s.theme !== void 0) {
			if (![
				"system",
				"light",
				"dark"
			].includes(s.theme)) throw invalid({ theme: s.theme });
			next.theme = s.theme;
		}
		if (s.haptics !== void 0) {
			if (typeof s.haptics !== "boolean") throw invalid({ haptics: s.haptics });
			next.haptics = s.haptics;
		}
		if (s.reminderMin !== void 0) next.reminderMin = requireMinute(s.reminderMin, "reminderMin");
		if (s.sound !== void 0) {
			if (typeof s.sound !== "boolean") throw invalid({ sound: s.sound });
			next.sound = s.sound;
		}
		if (s.skyMotion !== void 0) {
			if (typeof s.skyMotion !== "boolean") throw invalid({ skyMotion: s.skyMotion });
			next.skyMotion = s.skyMotion;
		}
		if (s.handedness !== void 0) {
			if (s.handedness !== "right" && s.handedness !== "left") throw invalid({ handedness: s.handedness });
			next.handedness = s.handedness;
		}
		if (s.backfillDays !== void 0) {
			if (!isCount(s.backfillDays)) throw invalid({ backfillDays: s.backfillDays });
			next.backfillDays = s.backfillDays;
		}
		if (s.anchorThreshold !== void 0) {
			if (!validThreshold(s.anchorThreshold, false)) throw invalid({ anchorThreshold: s.anchorThreshold });
			next.anchorThreshold = {
				window: s.anchorThreshold.window,
				minDone: s.anchorThreshold.minDone
			};
		}
		if (s.upgradeThreshold !== void 0) {
			if (!validThreshold(s.upgradeThreshold, true)) throw invalid({ upgradeThreshold: s.upgradeThreshold });
			next.upgradeThreshold = { ...s.upgradeThreshold };
		}
		return {
			...data,
			settings: next
		};
	};
	// src/domain/migrations.ts
	var isObj$1 = (v) => typeof v === "object" && v !== null && !Array.isArray(v);
	/** Id of the run the v2 -> v3 step builds from the day as it was last saved (SPEC §14.3). */
	var BASELINE_RUN_ID = "baseline";
	/** v1.1 settings default; a v2 document without settings used it. */
	var DEFAULT_DAY_START_MIN = 240;
	var cmp = (a, b) => {
		const x = String(a);
		const y = String(b);
		return x < y ? -1 : x > y ? 1 : 0;
	};
	/** tzOffsetMin of the check-in with the newest loggedAt: the offset the person last logged in, which is
	*  the best guess for where the document was last saved. undefined when no check-in has both. */
	function newestCheckInOffset(checkIns) {
		if (!isObj$1(checkIns)) return void 0;
		let newest;
		for (const c of Object.values(checkIns)) {
			if (!isObj$1(c) || typeof c.loggedAt !== "string" || typeof c.tzOffsetMin !== "number") continue;
			const ms = Date.parse(c.loggedAt);
			if (Number.isNaN(ms) || !Number.isFinite(c.tzOffsetMin)) continue;
			if (!newest || ms > newest.ms) newest = {
				ms,
				tz: c.tzOffsetMin
			};
		}
		return newest?.tz;
	}
	/** The v2 user's day as last saved, as the first run: non-archived entries in day order. Nothing when
	*  onboarding was not finished (completeOnboarding records it then) or the day has only bookends. */
	function baselineRuns(o) {
		if ((isObj$1(o.progress) ? o.progress : {}).onboardingStep !== "done" || !isObj$1(o.entries) || typeof o.updatedAt !== "string") return {};
		const live = Object.values(o.entries).filter((e) => isObj$1(e) && typeof e.id === "string" && typeof e.label === "string" && typeof e.order === "number" && (e.archivedAt === void 0 || e.archivedAt === null)).sort((a, b) => a.order - b.order || cmp(a.createdAt, b.createdAt) || cmp(a.id, b.id));
		if (!live.some((e) => e.role === void 0)) return {};
		const tz = newestCheckInOffset(o.checkIns) ?? 0;
		const dayStart = isObj$1(o.settings) && typeof o.settings.dayStartMin === "number" ? o.settings.dayStartMin : DEFAULT_DAY_START_MIN;
		const on = logicalDateOf(o.updatedAt, tz, dayStart);
		if (!on) return {};
		return { [BASELINE_RUN_ID]: {
			id: BASELINE_RUN_ID,
			kind: "baseline",
			on,
			at: o.updatedAt,
			entries: live.map((e) => ({
				id: e.id,
				label: e.label,
				rating: e.rating === "+" || e.rating === "-" || e.rating === "=" ? e.rating : null,
				...e.role === "wake" || e.role === "sleep" ? { role: e.role } : {}
			}))
		} };
	}
	/** Index i migrates schemaVersion i+1 -> i+2. */
	var MIGRATIONS = [(prev) => {
		const o = prev;
		const entries = isObj$1(o.entries) ? Object.fromEntries(Object.entries(o.entries).map(([k, e]) => {
			if (!isObj$1(e)) return [k, e];
			const { breakPlanId: _drop, ...rest } = e;
			return [k, rest];
		})) : o.entries;
		return {
			...o,
			schemaVersion: 2,
			entries,
			breakPlans: {}
		};
	}, (prev) => {
		const o = prev;
		return {
			...o,
			schemaVersion: 3,
			weeklyReviews: {},
			scorecardRuns: baselineRuns(o)
		};
	}];
	/** Loops from raw.schemaVersion up to SCHEMA_VERSION, then validateAppData.
	*  Throws SCHEMA_NEWER when raw is newer, INVALID_INPUT when malformed. */
	function migrate(raw) {
		const version = schemaVersionOf(raw);
		if (version === void 0 || !Number.isInteger(version) || version < 1) throw new DomainError("INVALID_INPUT", "schemaVersion");
		if (version > 3) throw new DomainError("SCHEMA_NEWER", version);
		let doc = raw;
		for (let v = version; v < 3; v++) {
			const step = MIGRATIONS[v - 1];
			if (!step) throw new DomainError("INVALID_INPUT", `migration ${v} -> ${v + 1}`);
			doc = step(doc);
		}
		return validateAppData(doc);
	}
	/** Reads schemaVersion without validating; undefined when absent or not a number. */
	function schemaVersionOf(raw) {
		if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return void 0;
		const v = raw.schemaVersion;
		return typeof v === "number" && !Number.isNaN(v) ? v : void 0;
	}
	// src/domain/validation.ts
	function defaultSettings() {
		return {
			dayStartMin: 240,
			theme: "system",
			haptics: true,
			sound: true,
			skyMotion: true,
			handedness: "right",
			backfillDays: 7,
			anchorThreshold: {
				window: 14,
				minDone: 10
			},
			upgradeThreshold: {
				window: 14,
				minDone: 12,
				minDaysOnLevel: 21
			}
		};
	}
	function defaultProgress() {
		return {
			onboardingStep: "welcome",
			rhythmAck: {}
		};
	}
	var fail$1 = (path) => {
		throw new DomainError("INVALID_INPUT", path);
	};
	var isObj = (v) => typeof v === "object" && v !== null && !Array.isArray(v);
	function obj(v, path) {
		return isObj(v) ? v : fail$1(path);
	}
	/** JSON drops undefined, and a hand-edited file may say null: both mean "absent" for optional fields. */
	var absent = (v) => v === void 0 || v === null;
	function str(v, path) {
		return typeof v === "string" ? v : fail$1(path);
	}
	/** A non-empty string that no plain object already answers to: the whole app reads `data.habits[id]`
	*  as undefined for an id it does not hold, and 'constructor' would find a function there.
	*  This also refuses such a document at launch, not only on import, with no repair. That is accepted:
	*  every id the app makes is a UUID or a fixed seed id ('baseline', 'hb-read'), and no migration
	*  renames one, so only a crafted or hand-edited file imported on an older build can hold one. */
	function id(v, path) {
		return typeof v === "string" && v.length > 0 && !isInheritedName(v) ? v : fail$1(path);
	}
	function num(v, path, opts = {}) {
		if (typeof v !== "number" || !Number.isFinite(v)) return fail$1(path);
		if (opts.int && !Number.isInteger(v)) return fail$1(path);
		if (opts.min !== void 0 && v < opts.min) return fail$1(path);
		if (opts.max !== void 0 && v > opts.max) return fail$1(path);
		return v;
	}
	var minute$1 = (v, path) => num(v, path, {
		int: true,
		min: 0,
		max: 1439
	});
	function bool(v, path) {
		return typeof v === "boolean" ? v : fail$1(path);
	}
	function oneOf(v, path, values) {
		return values.includes(v) ? v : fail$1(path);
	}
	function dateKey(v, path) {
		return isDateKey(v) ? v : fail$1(path);
	}
	function isoTime(v, path) {
		return typeof v === "string" && !Number.isNaN(Date.parse(v)) ? v : fail$1(path);
	}
	function list(v, path, item) {
		if (!Array.isArray(v)) return fail$1(path);
		return v.map((x, i) => item(x, `${path}[${i}]`));
	}
	function record(v, path, item) {
		const o = obj(v, path);
		const out = {};
		for (const [k, x] of Object.entries(o)) {
			if (isInheritedName(k)) fail$1(`${path}.${k}`);
			out[k] = item(x, `${path}.${k}`, k);
		}
		return out;
	}
	function optional(o, path, fields) {
		const out = {};
		for (const key of Object.keys(fields)) {
			const read = fields[key];
			if (read && !absent(o[key])) out[key] = read(o[key], `${path}.${key}`);
		}
		return out;
	}
	/** The record key must be the item's own id. */
	function keyedId(o, path, key) {
		const v = id(o.id, `${path}.id`);
		return v === key ? v : fail$1(`${path}.id`);
	}
	var WEEKDAYS$1 = [
		0,
		1,
		2,
		3,
		4,
		5,
		6
	];
	var RATINGS = [
		"+",
		"-",
		"="
	];
	function schedule$1(v, path) {
		const o = obj(v, path);
		const kind = oneOf(o.kind, `${path}.kind`, [
			"daily",
			"weekdays",
			"weekends",
			"custom"
		]);
		if (kind !== "custom") return { kind };
		const days = list(o.days, `${path}.days`, (x, p) => oneOf(x, p, WEEKDAYS$1));
		if (days.length === 0) return fail$1(`${path}.days`);
		return {
			kind,
			days: [...new Set(days)].sort((a, b) => a - b)
		};
	}
	function anchorRef(v, path) {
		const o = obj(v, path);
		return {
			type: oneOf(o.type, `${path}.type`, ["entry", "habit"]),
			id: id(o.id, `${path}.id`)
		};
	}
	function task(v, path) {
		const o = obj(v, path);
		return {
			id: id(o.id, `${path}.id`),
			text: str(o.text, `${path}.text`),
			lever: oneOf(o.lever, `${path}.lever`, ["obvious", "easy"]),
			...optional(o, path, { doneAt: isoTime }),
			createdAt: isoTime(o.createdAt, `${path}.createdAt`)
		};
	}
	var byFrom = (xs) => xs.map((x, i) => ({
		x,
		i
	})).sort((a, b) => a.x.from < b.x.from ? -1 : a.x.from > b.x.from ? 1 : a.i - b.i).map((p) => p.x);
	function settings(v, path) {
		const d = defaultSettings();
		if (absent(v)) return d;
		const o = obj(v, path);
		const at = (k) => `${path}.${k}`;
		const count = (x, p) => num(x, p, {
			int: true,
			min: 0,
			max: 3660
		});
		const threshold = (x, p, def) => {
			if (absent(x)) return def;
			const t = obj(x, p);
			const out = {};
			for (const k of Object.keys(def)) out[k] = absent(t[k]) ? def[k] : count(t[k], `${p}.${k}`);
			return out;
		};
		return {
			dayStartMin: absent(o.dayStartMin) ? d.dayStartMin : minute$1(o.dayStartMin, at("dayStartMin")),
			theme: absent(o.theme) ? d.theme : oneOf(o.theme, at("theme"), [
				"system",
				"light",
				"dark"
			]),
			haptics: absent(o.haptics) ? d.haptics : bool(o.haptics, at("haptics")),
			sound: absent(o.sound) ? d.sound : bool(o.sound, at("sound")),
			skyMotion: absent(o.skyMotion) ? d.skyMotion : bool(o.skyMotion, at("skyMotion")),
			...optional(o, path, { reminderMin: minute$1 }),
			handedness: absent(o.handedness) ? d.handedness : oneOf(o.handedness, at("handedness"), ["right", "left"]),
			backfillDays: absent(o.backfillDays) ? d.backfillDays : num(o.backfillDays, at("backfillDays"), {
				int: true,
				min: 0,
				max: 365
			}),
			anchorThreshold: threshold(o.anchorThreshold, at("anchorThreshold"), d.anchorThreshold),
			upgradeThreshold: threshold(o.upgradeThreshold, at("upgradeThreshold"), d.upgradeThreshold)
		};
	}
	function identity(v, path, key) {
		const o = obj(v, path);
		return {
			id: keyedId(o, path, key),
			statement: str(o.statement, `${path}.statement`),
			...optional(o, path, {
				desiredOutcome: str,
				archivedAt: isoTime
			}),
			order: num(o.order, `${path}.order`),
			createdAt: isoTime(o.createdAt, `${path}.createdAt`),
			updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`)
		};
	}
	function entry(v, path, key) {
		const o = obj(v, path);
		const rating = o.rating === null ? null : oneOf(o.rating, `${path}.rating`, RATINGS);
		return {
			id: keyedId(o, path, key),
			order: num(o.order, `${path}.order`),
			...optional(o, path, { role: (x, p) => oneOf(x, p, ["wake", "sleep"]) }),
			label: str(o.label, `${path}.label`),
			kind: oneOf(o.kind, `${path}.kind`, ["action", "event"]),
			...optional(o, path, {
				timeMin: minute$1,
				durationMin: (x, p) => num(x, p, {
					min: 0,
					max: 1440
				}),
				location: str
			}),
			schedule: schedule$1(o.schedule, `${path}.schedule`),
			rating,
			...optional(o, path, {
				ratingNote: str,
				oftenRushed: bool,
				archivedAt: isoTime
			}),
			...absent(o.role) && isEntryIcon(o.icon) ? { icon: o.icon } : {},
			createdAt: isoTime(o.createdAt, `${path}.createdAt`),
			updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`)
		};
	}
	function laws(v, path) {
		return optional(obj(v, path), path, {
			motive: str,
			obvious: (x, p) => {
				const l = obj(x, p);
				return {
					cue: str(l.cue, `${p}.cue`),
					...optional(l, p, { taskId: id })
				};
			},
			attractive: (x, p) => {
				const l = obj(x, p);
				const kind = oneOf(l.kind, `${p}.kind`, ["bundle", "reframe"]);
				return kind === "bundle" ? {
					kind,
					wanted: str(l.wanted, `${p}.wanted`)
				} : {
					kind,
					text: str(l.text, `${p}.text`)
				};
			},
			easy: (x, p) => {
				const l = obj(x, p);
				return {
					prep: str(l.prep, `${p}.prep`),
					...optional(l, p, {
						attachToEntryId: id,
						taskId: id
					})
				};
			},
			satisfying: (x, p) => ({ reward: str(obj(x, p).reward, `${p}.reward`) })
		});
	}
	function level(v, path) {
		const o = obj(v, path);
		return {
			from: dateKey(o.from, `${path}.from`),
			text: str(o.text, `${path}.text`),
			reason: oneOf(o.reason, `${path}.reason`, [
				"start",
				"shrink",
				"upgrade"
			])
		};
	}
	function datedSchedule(v, path) {
		const o = obj(v, path);
		return {
			from: dateKey(o.from, `${path}.from`),
			value: schedule$1(o.value, `${path}.value`)
		};
	}
	function nonEmpty(xs, path) {
		return xs.length > 0 ? xs : fail$1(path);
	}
	function habit(v, path, key) {
		const o = obj(v, path);
		return {
			id: keyedId(o, path, key),
			identityId: id(o.identityId, `${path}.identityId`),
			behavior: str(o.behavior, `${path}.behavior`),
			levels: byFrom(nonEmpty(list(o.levels, `${path}.levels`, level), `${path}.levels`)),
			schedules: byFrom(nonEmpty(list(o.schedules, `${path}.schedules`, datedSchedule), `${path}.schedules`)),
			startDate: dateKey(o.startDate, `${path}.startDate`),
			anchor: anchorRef(o.anchor, `${path}.anchor`),
			stackOrder: num(o.stackOrder, `${path}.stackOrder`),
			location: str(o.location, `${path}.location`),
			...optional(o, path, { timeMin: minute$1 }),
			laws: laws(o.laws, `${path}.laws`),
			tasks: list(o.tasks, `${path}.tasks`, task),
			lifecycle: oneOf(o.lifecycle, `${path}.lifecycle`, [
				"active",
				"paused",
				"retired"
			]),
			pauses: list(o.pauses, `${path}.pauses`, (x, p) => {
				const pz = obj(x, p);
				return {
					from: dateKey(pz.from, `${p}.from`),
					...optional(pz, p, { to: dateKey })
				};
			}),
			...isEntryIcon(o.icon) ? { icon: o.icon } : {},
			createdAt: isoTime(o.createdAt, `${path}.createdAt`),
			updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`),
			...optional(o, path, { retiredAt: isoTime })
		};
	}
	function checkIn(v, path, key) {
		const o = obj(v, path);
		const base = {
			habitId: id(o.habitId, `${path}.habitId`),
			date: dateKey(o.date, `${path}.date`),
			loggedAt: isoTime(o.loggedAt, `${path}.loggedAt`),
			tzOffsetMin: num(o.tzOffsetMin, `${path}.tzOffsetMin`, {
				min: -1440,
				max: 1440
			})
		};
		if (key !== `${base.habitId}|${base.date}`) fail$1(path);
		const status = oneOf(o.status, `${path}.status`, [
			"done",
			"skipped",
			"missed"
		]);
		switch (status) {
			case "done": return {
				...base,
				status,
				size: oneOf(o.size, `${path}.size`, ["twoMinute", "more"]),
				...optional(o, path, { feel: (x, p) => oneOf(x, p, [
					"light",
					"right",
					"heavy"
				]) }),
				...o.feelAsked === true ? { feelAsked: true } : {}
			};
			case "skipped": return {
				...base,
				status,
				reason: oneOf(o.reason, `${path}.reason`, [
					"sick",
					"rest",
					"travel",
					"other"
				])
			};
			case "missed": return {
				...base,
				status
			};
		}
	}
	var FEELINGS = [
		"tired",
		"bored",
		"stressed",
		"anxious",
		"lonely",
		"neutral"
	];
	var NEEDS = [
		"stress",
		"rest",
		"entertainment",
		"connection",
		"avoidance",
		"other"
	];
	var LEVERS = [
		"hide",
		"attract",
		"block",
		"contract"
	];
	var compareText = (a, b) => a < b ? -1 : a > b ? 1 : 0;
	/** Stable sort: equal keys keep the order they were stored in. */
	var stableSort = (xs, cmp) => xs.map((x, i) => ({
		x,
		i
	})).sort((a, b) => cmp(a.x, b.x) || a.i - b.i).map((p) => p.x);
	function planTask(v, path) {
		const o = obj(v, path);
		return {
			id: id(o.id, `${path}.id`),
			text: str(o.text, `${path}.text`),
			...optional(o, path, { doneAt: isoTime }),
			createdAt: isoTime(o.createdAt, `${path}.createdAt`)
		};
	}
	/** A cue note belongs to slips only; on an avoided event it is dropped. */
	function planEvent(v, path) {
		const e = obj(v, path);
		const type = oneOf(e.type, `${path}.type`, ["avoided", "slip"]);
		return {
			date: dateKey(e.date, `${path}.date`),
			at: isoTime(e.at, `${path}.at`),
			type,
			...type === "slip" ? optional(e, path, { cueNote: str }) : {}
		};
	}
	function planReview(v, path) {
		const r = obj(v, path);
		return {
			on: dateKey(r.on, `${path}.on`),
			...optional(r, path, {
				at: isoTime,
				helped: (x, p) => oneOf(x, p, [...LEVERS, "unsure"]),
				cue: (x, p) => oneOf(x, p, [
					"present",
					"less",
					"gone"
				])
			})
		};
	}
	/** Shape only. Cross-record rules (entry, identity, one live plan per entry, status fields) are
	*  repaired afterwards by repairPlans. */
	function breakPlan(v, path, key) {
		const o = obj(v, path);
		const cue = obj(o.cue, `${path}.cue`);
		const feelings = list(cue.feelings, `${path}.cue.feelings`, (x, p) => oneOf(x, p, FEELINGS));
		const need = absent(o.need) ? void 0 : oneOf(o.need, `${path}.need`, NEEDS);
		return {
			id: keyedId(o, path, key),
			entryId: id(o.entryId, `${path}.entryId`),
			...optional(o, path, {
				identityId: id,
				statement: (x, p) => {
					const s = obj(x, p);
					return {
						kind: oneOf(s.kind, `${p}.kind`, ["iAm", "iAmNot"]),
						text: str(s.text, `${p}.text`)
					};
				}
			}),
			cue: {
				...optional(cue, `${path}.cue`, {
					precedingEntryId: id,
					people: str
				}),
				feelings: [...new Set(feelings)]
			},
			...need === void 0 ? {} : { need },
			...need === "other" ? optional(o, path, { needNote: str }) : {},
			invisible: list(o.invisible, `${path}.invisible`, planTask),
			difficult: list(o.difficult, `${path}.difficult`, planTask),
			...optional(o, path, {
				unattractive: (x, p) => optional(obj(x, p), p, {
					reframe: str,
					pointAndCall: str
				}),
				unsatisfying: (x, p) => optional(obj(x, p), p, {
					partner: str,
					consequence: str
				}),
				replacementHabitId: id
			}),
			events: stableSort(list(o.events, `${path}.events`, planEvent), (a, b) => compareText(a.date, b.date) || compareText(a.at, b.at)),
			reviews: absent(o.reviews) ? [] : stableSort(list(o.reviews, `${path}.reviews`, planReview), (a, b) => compareText(a.on, b.on)),
			startDate: dateKey(o.startDate, `${path}.startDate`),
			status: oneOf(o.status, `${path}.status`, ["active", "ended"]),
			...optional(o, path, {
				reviewOn: dateKey,
				slipCheckAckOn: dateKey,
				endedAt: isoTime
			}),
			createdAt: isoTime(o.createdAt, `${path}.createdAt`),
			updatedAt: isoTime(o.updatedAt, `${path}.updatedAt`)
		};
	}
	/** startDate + 7, unless that runs past 9999-12-31: the repaired document is stored and read back by
	*  this validator, so a derived date must be a DateKey too. The plan's own start is one. */
	function firstReviewOn(startDate) {
		const due = addDays(startDate, 7);
		return isDateKey(due) ? due : startDate;
	}
	/** Newest createdAt first, id breaking a tie: the same pick as breakPlan.livePlanFor. */
	var newerPlan = (a, b) => (compareText(b.createdAt, a.createdAt) || compareText(b.id, a.id)) < 0;
	/** SPEC §13.3 repair pass over validated plans. Never fails, except for a plan on an unknown entry
	*  (INVALID_INPUT at breakPlans.{id}.entryId).
	*  - A live plan on an archived entry or a bookend is ended (endedAt = updatedAt, reviewOn removed).
	*  - Of several live plans on one entry, the newest by createdAt stays live; the others are ended.
	*  - ended: endedAt defaults to updatedAt and reviewOn is removed. active: reviewOn defaults to
	*    startDate + 7 (startDate itself when that would pass 9999-12-31) and endedAt is removed.
	*  - An unknown cue.precedingEntryId, identityId or replacementHabitId is dropped. A replacement that is
	*    retired stays: it is history.
	*  Returns fresh plan objects; the input is not mutated. */
	function repairPlans(entries, plans, habits, identities) {
		const live = /* @__PURE__ */ new Map();
		for (const [key, p] of Object.entries(plans)) {
			const e = own(entries, p.entryId);
			if (!e) return fail$1(`breakPlans.${key}.entryId`);
			if (p.status !== "active" || e.archivedAt || e.role) continue;
			const cur = live.get(p.entryId);
			if (!cur || newerPlan(p, cur)) live.set(p.entryId, p);
		}
		const out = {};
		for (const [key, p] of Object.entries(plans)) {
			const next = {
				...p,
				cue: { ...p.cue }
			};
			if (next.status === "active" && live.get(p.entryId) !== p) {
				next.status = "ended";
				next.endedAt = next.updatedAt;
			}
			if (next.status === "ended") {
				next.endedAt ??= next.updatedAt;
				delete next.reviewOn;
			} else {
				next.reviewOn ??= firstReviewOn(next.startDate);
				delete next.endedAt;
			}
			const cueId = next.cue.precedingEntryId;
			if (cueId !== void 0 && !own(entries, cueId)) delete next.cue.precedingEntryId;
			if (next.identityId !== void 0 && !own(identities, next.identityId)) delete next.identityId;
			if (next.replacementHabitId !== void 0 && !own(habits, next.replacementHabitId)) delete next.replacementHabitId;
			out[key] = next;
		}
		return out;
	}
	function progress(v, path) {
		const o = obj(v, path);
		return {
			onboardingStep: oneOf(o.onboardingStep, `${path}.onboardingStep`, [
				"welcome",
				"list",
				"identity",
				"rate",
				"summary",
				"done"
			]),
			...optional(o, path, {
				listedAt: isoTime,
				identityAt: isoTime,
				ratedAt: isoTime,
				firstHabitPromptAt: isoTime,
				lastExportAt: isoTime,
				backfillDismissedOn: dateKey,
				awayDeclinedOn: dateKey,
				reminderAskedOn: dateKey,
				backupReminderDismissedOn: dateKey,
				reviewDismissedWeek: dateKey
			}),
			rhythmAck: absent(o.rhythmAck) ? {} : record(o.rhythmAck, `${path}.rhythmAck`, (x, p) => dateKey(x, p)),
			...isDateKey(o.feelAskedOn) ? { feelAskedOn: o.feelAskedOn } : {}
		};
	}
	/** Notes are stored as recordWeeklyReview writes them: trimmed, capped, empty ones dropped. */
	function weeklyReview(v, path, key) {
		const o = obj(v, path);
		const week = dateKey(o.week, `${path}.week`);
		if (week !== key) fail$1(`${path}.week`);
		const out = {
			week,
			at: isoTime(o.at, `${path}.at`)
		};
		for (const field of [
			"helped",
			"hard",
			"next"
		]) {
			if (absent(o[field])) continue;
			const text = reviewNote(str(o[field], `${path}.${field}`));
			if (text !== void 0) out[field] = text;
		}
		return out;
	}
	function runEntry(v, path) {
		const o = obj(v, path);
		return {
			id: id(o.id, `${path}.id`),
			label: str(o.label, `${path}.label`),
			rating: o.rating === null ? null : oneOf(o.rating, `${path}.rating`, RATINGS),
			...optional(o, path, { role: (x, p) => oneOf(x, p, ["wake", "sleep"]) })
		};
	}
	/** Shape only. A run is history, so its entries may name ids that no longer exist. */
	function scorecardRun(v, path, key) {
		const o = obj(v, path);
		return {
			id: keyedId(o, path, key),
			kind: oneOf(o.kind, `${path}.kind`, ["baseline", "rerun"]),
			on: dateKey(o.on, `${path}.on`),
			at: isoTime(o.at, `${path}.at`),
			entries: list(o.entries, `${path}.entries`, runEntry)
		};
	}
	/** A review is named by its Monday: one on another day can never be opened, so it is dropped. */
	function repairReviews(reviews) {
		return Object.fromEntries(Object.entries(reviews).filter(([, r]) => isMondayKey(r.week)));
	}
	/** A repeated entry id keeps its first occurrence; a run left with no entries is dropped. */
	function repairRuns(runs) {
		const out = {};
		for (const [key, run] of Object.entries(runs)) {
			const seen = /* @__PURE__ */ new Set();
			const entries = run.entries.filter((e) => {
				if (seen.has(e.id)) return false;
				seen.add(e.id);
				return true;
			});
			if (entries.length > 0) out[key] = {
				...run,
				entries
			};
		}
		return out;
	}
	/** At most one active wake and one active sleep bookend: every ordering rule relies on it. */
	function checkBookends(entries) {
		for (const role of ["wake", "sleep"]) {
			const extra = Object.values(entries).filter((e) => e.role === role && !e.archivedAt)[1];
			if (extra) fail$1(`entries.${extra.id}.role`);
		}
	}
	/** The highest rev a document keeps as it is. Past 2^53, rev + 1 === rev, and a tab adopts another
	*  tab's save only for a strictly higher rev, so a frozen counter silently ends sync between tabs. A
	*  larger rev (a crafted backup, or one an older build stored from such a file) is not refused: it
	*  restarts at REV_RESTART, from where it counts up exactly and stays under this cap, so the document
	*  heals on its next load and keeps syncing. Pinning it at the cap instead lowered every later save
	*  back to the cap, and no tab adopted another's edit again. A rev at or below the cap is kept as it
	*  is. Nothing the app builds comes near it; a document an older build stored right at the cap can
	*  still cross it while two tabs are open, and then heals when they relaunch. */
	var MAX_REV = 2 ** 52;
	/** Where a rev above MAX_REV restarts. Persistence counts a rev from outside the tab (an imported file,
	*  a stored value) for at most this much, so every rev it builds on stays far below MAX_REV. */
	var REV_RESTART = 2 ** 50;
	/** Throws DomainError('INVALID_INPUT', detail) on a wrong shape; returns a copy with defaults filled.
	*  Expects schemaVersion === SCHEMA_VERSION (run migrate() first); a newer one throws SCHEMA_NEWER. */
	function validateAppData(raw) {
		const o = obj(raw, "$");
		if (typeof o.schemaVersion === "number" && o.schemaVersion > 3) throw new DomainError("SCHEMA_NEWER", o.schemaVersion);
		if (o.schemaVersion !== 3) fail$1("schemaVersion");
		const entries = record(o.entries, "entries", entry);
		checkBookends(entries);
		const rev = num(o.rev, "rev", {
			int: true,
			min: 0
		});
		const head = {
			schemaVersion: 3,
			rev: rev > MAX_REV ? REV_RESTART : rev,
			createdAt: isoTime(o.createdAt, "createdAt"),
			updatedAt: isoTime(o.updatedAt, "updatedAt"),
			settings: settings(o.settings, "settings")
		};
		const identities = record(o.identities, "identities", identity);
		const habits = record(o.habits, "habits", habit);
		const checkIns = record(o.checkIns, "checkIns", checkIn);
		const plans = absent(o.breakPlans) ? {} : record(o.breakPlans, "breakPlans", breakPlan);
		return {
			...head,
			identities,
			entries,
			habits,
			checkIns,
			breakPlans: repairPlans(entries, plans, habits, identities),
			progress: progress(o.progress, "progress"),
			weeklyReviews: absent(o.weeklyReviews) ? {} : repairReviews(record(o.weeklyReviews, "weeklyReviews", weeklyReview)),
			scorecardRuns: absent(o.scorecardRuns) ? {} : repairRuns(record(o.scorecardRuns, "scorecardRuns", scorecardRun))
		};
	}
	// src/domain/empty.ts
	/** A fresh document. Bookends are created when the user enters O2 (commands.createBookends). */
	function emptyData(now) {
		return {
			schemaVersion: 3,
			rev: 0,
			createdAt: now,
			updatedAt: now,
			settings: defaultSettings(),
			identities: {},
			entries: {},
			habits: {},
			checkIns: {},
			breakPlans: {},
			progress: defaultProgress(),
			weeklyReviews: {},
			scorecardRuns: {}
		};
	}
	// src/domain/seed.ts
	var hm = (h, m = 0) => h * 60 + m;
	var DAILY = { kind: "daily" };
	var WEEKDAYS = { kind: "weekdays" };
	var TZ_OFFSET_MIN = 420;
	var IDENTITIES = [
		{
			key: "read",
			statement: "đọc sách"
		},
		{
			key: "health",
			statement: "giữ sức khỏe"
		},
		{
			key: "code",
			statement: "viết code cẩn thận"
		}
	];
	/** The weekday Scorecard, rows 1–20 of SPEC §6. Rows 9, 11, 13 and 14 fill the working day hour by hour
	*  (2026-10-24), so the sky on Ngày has every part of the day to show. */
	var ENTRIES = [
		{
			timeMin: hm(6, 30),
			label: "Chuông báo thức reo",
			kind: "event",
			location: "phòng ngủ",
			schedule: DAILY,
			rating: "=",
			role: "wake"
		},
		{
			timeMin: hm(6, 32),
			label: "Lướt điện thoại trên giường",
			kind: "action",
			location: "phòng ngủ",
			schedule: DAILY,
			rating: "-"
		},
		{
			timeMin: hm(6, 50),
			label: "Đánh răng",
			kind: "action",
			location: "phòng tắm",
			schedule: DAILY,
			rating: "+"
		},
		{
			timeMin: hm(7),
			label: "Pha cà phê",
			kind: "action",
			location: "bàn ăn",
			schedule: DAILY,
			rating: "="
		},
		{
			timeMin: hm(7, 15),
			label: "Ăn sáng cùng gia đình",
			kind: "action",
			location: "bàn ăn",
			schedule: DAILY,
			rating: "+",
			oftenRushed: true
		},
		{
			timeMin: hm(7, 45),
			label: "Chạy xe đi làm",
			kind: "action",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(8, 30),
			label: "Ngồi vào bàn, mở laptop",
			kind: "action",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(9, 15),
			label: "Họp đầu ngày",
			kind: "event",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(10),
			label: "Pha trà giữa buổi",
			kind: "action",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "+"
		},
		{
			timeMin: hm(11, 45),
			label: "Gập laptop đi ăn trưa",
			kind: "action",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(12),
			label: "Ăn trưa cùng đồng nghiệp",
			kind: "action",
			location: "quán cơm",
			schedule: WEEKDAYS,
			rating: "+"
		},
		{
			timeMin: hm(12, 30),
			label: "Lướt mạng xã hội sau bữa trưa",
			kind: "action",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "-"
		},
		{
			timeMin: hm(14),
			label: "Họp nhóm buổi chiều",
			kind: "event",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(16),
			label: "Đứng dậy rót nước",
			kind: "action",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "+"
		},
		{
			timeMin: hm(17, 45),
			label: "Hết giờ làm",
			kind: "event",
			location: "văn phòng",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(18, 30),
			label: "Về đến nhà",
			kind: "action",
			location: "phòng khách",
			schedule: WEEKDAYS,
			rating: "="
		},
		{
			timeMin: hm(19),
			label: "Ăn tối",
			kind: "action",
			location: "bàn ăn",
			schedule: DAILY,
			rating: "+"
		},
		{
			timeMin: hm(21),
			label: "Xem YouTube trên sofa",
			kind: "action",
			location: "phòng khách",
			schedule: DAILY,
			rating: "-"
		},
		{
			timeMin: hm(22, 30),
			label: "Lên giường",
			kind: "action",
			location: "phòng ngủ",
			schedule: DAILY,
			rating: "+"
		},
		{
			timeMin: hm(23, 30),
			label: "Đi ngủ",
			kind: "action",
			location: "phòng ngủ",
			schedule: DAILY,
			rating: "-",
			role: "sleep",
			ratingNote: "Muốn ngủ trước 23:00"
		}
	];
	var MORE = { status: "more" };
	var MISSED = { status: "missed" };
	var HABITS = [
		{
			key: "H1",
			identity: "read",
			anchor: { entry: 4 },
			twoMinute: "Mở sách, đọc 1 trang",
			behavior: "Đọc sách 20 phút",
			location: "bàn ăn",
			schedule: DAILY,
			startDaysAgo: 40,
			marks: {
				3: MORE,
				8: MORE,
				12: {
					status: "skipped",
					reason: "sick"
				},
				15: MORE,
				20: MISSED
			},
			feels: {
				2: "light",
				9: "light",
				16: "right"
			}
		},
		{
			key: "H3",
			identity: "code",
			anchor: { habit: "H1" },
			twoMinute: "Viết 1 dòng vào sổ",
			behavior: "Ghi lại 1 điều học được hôm qua",
			location: "bàn ăn",
			schedule: DAILY,
			startDaysAgo: 18,
			marks: { 1: MISSED },
			feels: {
				2: "heavy",
				6: "heavy"
			}
		},
		{
			key: "H4",
			identity: "health",
			anchor: { entry: 16 },
			twoMinute: "Trải thảm, giãn cơ 1 động tác",
			behavior: "Giãn cơ 10 phút",
			location: "phòng khách",
			schedule: WEEKDAYS,
			startDaysAgo: 30,
			marks: {
				1: MISSED,
				2: MISSED,
				16: MISSED,
				17: MISSED
			}
		},
		{
			key: "H5",
			identity: "health",
			anchor: { entry: 17 },
			twoMinute: "Rót cốc nước để sẵn cạnh giường",
			behavior: "Uống đủ nước buổi tối",
			location: "bàn ăn",
			schedule: DAILY,
			startDaysAgo: 10,
			marks: { 1: { status: "unlogged" } },
			feels: { 9: "right" }
		},
		{
			key: "H6",
			identity: "code",
			anchor: { entry: 9 },
			twoMinute: "Đọc lại 1 đoạn code của mình",
			behavior: "Đọc lại code của mình 15 phút",
			location: "văn phòng",
			schedule: WEEKDAYS,
			startDaysAgo: 14,
			marks: {}
		},
		{
			key: "H7",
			identity: "health",
			anchor: { entry: 13 },
			twoMinute: "Đứng dậy đi 100 bước",
			behavior: "Đi bộ 10 phút sau họp",
			location: "hành lang",
			schedule: WEEKDAYS,
			startDaysAgo: 21,
			marks: { 5: MISSED }
		}
	];
	/** H1's Four Laws (row H2 of SPEC §6) and H4's prep, which shows under "Hết giờ làm" (row 15). */
	var H1_OBVIOUS_CUE = "Đặt sách lên bàn ăn từ tối hôm trước";
	var H4_PREP = "Để thảm tập dựng sẵn cạnh sofa";
	var H4_PREP_ENTRY = 15;
	var iso = (d, hhmm) => `${d}T${hhmm}:00.000Z`;
	var pad2 = (n) => String(n).padStart(2, "0");
	/** The instant of local time `localMin` on day `d` for the demo person (UTC+7), as an ISO string. */
	function localIso(d, localMin) {
		const utc = localMin - TZ_OFFSET_MIN;
		const m = (utc + 1440) % 1440;
		return iso(utc < 0 ? addDays(d, -1) : d, `${pad2(Math.floor(m / 60))}:${pad2(m % 60)}`);
	}
	var PLANS = [{
		entry: 2,
		cueEntry: 1,
		identity: "health",
		startDaysAgo: 9,
		aroundMin: hm(6, 35),
		feelings: ["tired"],
		need: "rest",
		statement: {
			kind: "iAmNot",
			text: "lướt điện thoại trước khi ra khỏi giường"
		},
		invisible: [{
			text: "Chuyển cục sạc ra khỏi phòng ngủ",
			doneDaysAgo: 8
		}],
		difficult: [{
			text: "Đăng xuất mạng xã hội, không lưu mật khẩu",
			doneDaysAgo: 7
		}],
		unattractive: { pointAndCall: "Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn." },
		avoided: {
			9: 1,
			8: 2,
			7: 2,
			6: 2,
			5: 2,
			3: 2,
			2: 2,
			1: 1
		},
		slips: [{
			daysAgo: 4,
			note: "vừa tắt báo thức"
		}]
	}, {
		entry: 18,
		cueEntry: 17,
		identity: "read",
		startDaysAgo: 5,
		aroundMin: hm(21, 5),
		feelings: [],
		need: "stress",
		invisible: [],
		difficult: [{ text: "Tắt tự động phát tập tiếp theo" }],
		unsatisfying: {
			partner: "Lan",
			consequence: "rửa bát cả tuần"
		},
		avoided: {
			5: 1,
			4: 1
		},
		slips: [{
			daysAgo: 2,
			note: "vừa ăn tối xong"
		}, {
			daysAgo: 1,
			note: "mệt sau giờ làm"
		}]
	}];
	function demoPlan(seed, today, newId, ids) {
		const id = newId();
		const day = (ago) => addDays(today, -ago);
		const startDate = day(seed.startDaysAgo);
		const createdAt = localIso(startDate, seed.aroundMin - 30);
		const tasks = (list) => list.map(({ text, doneDaysAgo }) => ({
			id: newId(),
			text,
			...doneDaysAgo === void 0 ? {} : { doneAt: localIso(day(doneDaysAgo), hm(20)) },
			createdAt
		}));
		const invisible = tasks(seed.invisible);
		const difficult = tasks(seed.difficult);
		const events = [...Object.entries(seed.avoided).flatMap(([ago, n]) => Array.from({ length: n }, (_, i) => ({
			date: day(Number(ago)),
			at: localIso(day(Number(ago)), seed.aroundMin + 10 * i),
			type: "avoided"
		}))), ...seed.slips.map(({ daysAgo, note }) => ({
			date: day(daysAgo),
			at: localIso(day(daysAgo), seed.aroundMin + 25),
			type: "slip",
			cueNote: note
		}))].sort((a, b) => a.date < b.date ? -1 : a.date > b.date ? 1 : a.at < b.at ? -1 : a.at > b.at ? 1 : 0);
		const stamps = [
			createdAt,
			...events.map((e) => e.at),
			...[...invisible, ...difficult].flatMap((t) => t.doneAt ? [t.doneAt] : [])
		];
		return {
			id,
			entryId: ids.entry(seed.entry),
			identityId: ids.identity,
			...seed.statement ? { statement: seed.statement } : {},
			cue: {
				precedingEntryId: ids.entry(seed.cueEntry),
				feelings: seed.feelings
			},
			need: seed.need,
			invisible,
			difficult,
			...seed.unattractive ? { unattractive: seed.unattractive } : {},
			...seed.unsatisfying ? { unsatisfying: seed.unsatisfying } : {},
			events,
			reviews: [],
			startDate,
			status: "active",
			reviewOn: addDays(startDate, 7),
			createdAt,
			updatedAt: stamps.reduce((a, b) => a > b ? a : b)
		};
	}
	/** The baseline the demo person rated on firstDay differs from today's day (SPEC §14.3 R0): "Về đến
	*  nhà" was not in it yet, "Xem điện thoại lúc ăn sáng" (−) was, after row 5, and rows 17 "Ăn tối"
	*  and 19 "Lên giường" were rated =. */
	var R0_WITHOUT_ROW = 16;
	var R0_GONE = {
		label: "Xem điện thoại lúc ăn sáng",
		rating: "-",
		afterRow: 5
	};
	var R0_NEUTRAL_ROWS = [17, 19];
	/** R0, the gone entry's id and R1 are drawn in that order, after every other id. */
	function demoRuns(data, firstDay, today, newId) {
		const current = snapshotEntries(data);
		const r0Id = newId();
		const goneId = newId();
		const r1Id = newId();
		const r0Entries = current.flatMap((e, i) => {
			const row = i + 1;
			if (row === R0_WITHOUT_ROW) return [];
			const then = R0_NEUTRAL_ROWS.includes(row) ? {
				...e,
				rating: "="
			} : e;
			return row === R0_GONE.afterRow ? [then, {
				id: goneId,
				label: R0_GONE.label,
				rating: R0_GONE.rating
			}] : [then];
		});
		const r1On = addDays(today, -30);
		return {
			[r0Id]: {
				id: r0Id,
				kind: "baseline",
				on: firstDay,
				at: iso(firstDay, "00:30"),
				entries: r0Entries
			},
			[r1Id]: {
				id: r1Id,
				kind: "rerun",
				on: r1On,
				at: localIso(r1On, hm(20)),
				entries: current
			}
		};
	}
	/** Last review week's notes (the week before the current review week), quoted back on R1. */
	function demoReviews(today) {
		const week = addDays(reviewWeek(today), -7);
		return { [week]: {
			week,
			at: localIso(addDays(week, 6), hm(21)),
			helped: "Để sách sẵn trên bàn ăn từ tối",
			hard: "Hai tối về muộn, quên giãn cơ",
			next: "Giãn cơ ngay khi thay quần áo"
		} };
	}
	/** Scheduled days from yesterday back to the start date, newest first. */
	function countedDays(h, today) {
		const out = [];
		for (let d = addDays(today, -1); d >= h.startDate; d = addDays(d, -1)) if (isScheduled(h, d)) out.push(d);
		return out;
	}
	function history(h, today, marks, feels = {}) {
		return countedDays(h, today).flatMap((date, i) => {
			const base = {
				habitId: h.id,
				date,
				loggedAt: iso(date, "12:00"),
				tzOffsetMin: TZ_OFFSET_MIN
			};
			const mark = marks[i + 1];
			const feel = feels[i + 1];
			const felt = feel === void 0 ? {} : { feel };
			switch (mark?.status) {
				case void 0: return [{
					...base,
					status: "done",
					size: "twoMinute",
					...felt
				}];
				case "more": return [{
					...base,
					status: "done",
					size: "more",
					...felt
				}];
				case "skipped": return [{
					...base,
					status: "skipped",
					reason: mark.reason
				}];
				case "missed": return [{
					...base,
					status: "missed"
				}];
				case "unlogged": return [];
			}
		});
	}
	/** Deterministic demo profile for a given `today` (SPEC §6): 20 entries, 3 identities, H1, H3 to H7
	*  with the exact rhythm states listed there, break plans P1, P2 (SPEC §13.8), and the v1.2 feels,
	*  runs R0 and R1 and last week's review (SPEC §14.3), valid on every weekday. onboardingStep 'done',
	*  ratedAt set. */
	function makeDemoData(today, newId, now) {
		const firstDay = addDays(today, -(Math.max(...HABITS.map((h) => h.startDaysAgo)) + 1));
		const setUp = (hhmm) => iso(firstDay, hhmm);
		const identityIds = {
			read: newId(),
			health: newId(),
			code: newId()
		};
		const identities = {};
		IDENTITIES.forEach((seed, i) => {
			const id = identityIds[seed.key];
			identities[id] = {
				id,
				statement: seed.statement,
				order: i + 1,
				createdAt: setUp("00:20"),
				updatedAt: setUp("00:20")
			};
		});
		const entryIds = [];
		const entries = {};
		ENTRIES.forEach((seed, i) => {
			const id = newId();
			entryIds.push(id);
			const order = seed.role === "wake" ? WAKE_ORDER : seed.role === "sleep" ? SLEEP_ORDER : WAKE_ORDER * (i + 1);
			entries[id] = {
				id,
				order,
				...seed.role ? { role: seed.role } : {},
				label: seed.label,
				kind: seed.kind,
				timeMin: seed.timeMin,
				...seed.location ? { location: seed.location } : {},
				schedule: seed.schedule,
				rating: seed.rating,
				...seed.ratingNote ? { ratingNote: seed.ratingNote } : {},
				...seed.oftenRushed ? { oftenRushed: true } : {},
				createdAt: setUp("00:10"),
				updatedAt: setUp("00:30")
			};
		});
		const entryId = (row) => entryIds[row - 1] ?? "";
		const habitIds = {
			H1: newId(),
			H3: newId(),
			H4: newId(),
			H5: newId(),
			H6: newId(),
			H7: newId()
		};
		const habits = {};
		const checkIns = {};
		for (const seed of HABITS) {
			const id = habitIds[seed.key];
			const startDate = addDays(today, -seed.startDaysAgo);
			const created = iso(addDays(startDate, -1), "13:00");
			let laws = {};
			const tasks = [];
			if (seed.key === "H1") {
				const taskId = newId();
				const doneAt = iso(addDays(startDate, -1), "14:00");
				tasks.push({
					id: taskId,
					text: H1_OBVIOUS_CUE,
					lever: "obvious",
					doneAt,
					createdAt: created
				});
				laws = {
					motive: "đầu óc thư thả trước giờ làm",
					obvious: {
						cue: H1_OBVIOUS_CUE,
						taskId
					},
					attractive: {
						kind: "bundle",
						wanted: "lướt tin 5 phút"
					},
					satisfying: { reward: "Gạch chân câu thích nhất" }
				};
			} else if (seed.key === "H4") laws = { easy: {
				prep: H4_PREP,
				attachToEntryId: entryId(H4_PREP_ENTRY)
			} };
			const h = {
				id,
				identityId: identityIds[seed.identity],
				behavior: seed.behavior,
				levels: [{
					from: startDate,
					text: seed.twoMinute,
					reason: "start"
				}],
				schedules: [{
					from: startDate,
					value: seed.schedule
				}],
				startDate,
				anchor: "entry" in seed.anchor ? {
					type: "entry",
					id: entryId(seed.anchor.entry)
				} : {
					type: "habit",
					id: habitIds[seed.anchor.habit]
				},
				stackOrder: 1,
				location: seed.location,
				laws,
				tasks,
				lifecycle: "active",
				pauses: [],
				createdAt: created,
				updatedAt: created
			};
			habits[id] = h;
			for (const c of history(h, today, seed.marks, seed.feels)) checkIns[`${c.habitId}|${c.date}`] = c;
		}
		const breakPlans = {};
		for (const seed of PLANS) {
			const p = demoPlan(seed, today, newId, {
				entry: entryId,
				identity: identityIds[seed.identity]
			});
			breakPlans[p.id] = p;
		}
		const data = {
			schemaVersion: 3,
			rev: 0,
			createdAt: setUp("00:00"),
			updatedAt: now,
			settings: defaultSettings(),
			identities,
			entries,
			habits,
			checkIns,
			breakPlans,
			progress: {
				...defaultProgress(),
				onboardingStep: "done",
				listedAt: setUp("00:15"),
				identityAt: setUp("00:20"),
				ratedAt: setUp("00:30"),
				firstHabitPromptAt: setUp("00:35")
			},
			weeklyReviews: demoReviews(today),
			scorecardRuns: {}
		};
		return {
			...data,
			scorecardRuns: demoRuns(data, firstDay, today, newId)
		};
	}
	// src/domain/timeline.ts
	/** Gaps longer than this are drawn compressed with a label instead of as vertical space. */
	var COMPRESS_GAP_MIN = 120;
	var MIN_RUN = 4;
	var NEW_DAYS = 7;
	/** Rule 3: known dayRel positions, with unknown ones interpolated linearly by index between the
	*  nearest known neighbours. Entries outside the known range stay undefined. Never displayed. */
	function positions(known) {
		const out = [...known];
		let prev = -1;
		for (let i = 0; i < known.length; i++) {
			const v = known[i];
			if (v === void 0) continue;
			const pv = known[prev];
			if (prev >= 0 && pv !== void 0 && i - prev > 1) for (let j = prev + 1; j < i; j++) out[j] = pv + (v - pv) * (j - prev) / (i - prev);
			prev = i;
		}
		return out;
	}
	/** Rule 4: index of the entry the now marker goes in front of, or undefined when now is not
	*  bracketed by a known time at or before it and a known time after it. */
	function nowIndex(known, nowRel) {
		const i = positions(known).findIndex((p) => p !== void 0 && p > nowRel);
		if (i <= 0) return void 0;
		const knownBefore = known.slice(0, i).some((k) => k !== void 0 && k <= nowRel);
		const knownAfter = known.slice(i).some((k) => k !== void 0 && k > nowRel);
		return knownBefore && knownAfter ? i : void 0;
	}
	/** Rule 5: maximal runs of at least MIN_RUN quiet entries, as [start, end) index pairs. An entry with a
	*  live break plan counts like one that anchors a habit (SPEC §13.5): it and its direct neighbours
	*  always stay visible. */
	function quietRuns(stacks, hasPrep, hasPlan, now) {
		const pinned = stacks.map((s, i) => s.habits.length > 0 || !!hasPlan[i]);
		const quiet = stacks.map((s, i) => !s.entry.role && !pinned[i] && !pinned[i - 1] && !pinned[i + 1] && !hasPrep[i] && i !== now && (now === void 0 || i !== now - 1));
		const runs = [];
		for (let i = 0; i < quiet.length;) {
			if (!quiet[i]) {
				i++;
				continue;
			}
			let j = i;
			while (quiet[j]) j++;
			if (j - i >= MIN_RUN) runs.push([i, j]);
			i = j;
		}
		return runs;
	}
	/** Prep lines (laws.easy with attachToEntryId) of active habits due today, keyed by entry, in day
	*  order. A habit that is not due today (off its schedule, before its start date, paused) asks for
	*  no preparation. */
	function prepLinesByEntry(stacks, orphans, today) {
		const out = /* @__PURE__ */ new Map();
		for (const h of [...stacks.flatMap((s) => s.habits), ...orphans]) {
			const easy = h.laws.easy;
			if (h.lifecycle !== "active" || !isScheduled(h, today) || !easy?.attachToEntryId || !easy.prep.trim()) continue;
			const line = {
				habitId: h.id,
				text: easy.prep
			};
			const lines = out.get(easy.attachToEntryId);
			if (lines) lines.push(line);
			else out.set(easy.attachToEntryId, [line]);
		}
		return out;
	}
	/** `endOf` is one anchorEnds(data) for the whole day, so each chain is walked once, not once per row;
	*  `statsOf` is one habitStatsFor(data, today), so the check-ins are read once, not once per row. */
	function habitItem(data, h, today, endOf, statsOf) {
		const stats = statsOf(h);
		const timeMin = h.timeMin ?? endOf(h.anchor);
		const attractive = h.laws.attractive;
		return {
			kind: "habit",
			habit: h,
			anchorLabel: anchorLabel(data, h.anchor, today),
			anchorKind: anchorKindOf(data, h.anchor),
			chained: h.anchor.type === "habit",
			...timeMin === void 0 ? {} : { timeMin },
			stats,
			isNew: diffDays(today, h.startDate) < NEW_DAYS,
			...attractive?.kind === "bundle" ? { bundle: {
				text: attractive.wanted,
				unlocked: stats.today === "done"
			} } : {},
			issues: issuesFor(data, h, today)
		};
	}
	/** `opts.stats`, when given, must be habitStatsFor(data, today): a caller that rebuilds the day every
	*  minute keeps one per (data, today), so the minute tick does not work the stats out again. */
	function buildTimeline(data, today, nowMin, opts) {
		const { dayStartMin } = data.settings;
		const stacks = dayStacks(data);
		const endOf = anchorEnds(data);
		const statsOf = opts.stats ?? habitStatsFor(data, today);
		const placed = new Set(stacks.flatMap((s) => s.habits.map((h) => h.id)));
		const orphans = Object.values(data.habits).filter((h) => h.lifecycle !== "retired" && !placed.has(h.id)).sort((a, b) => a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0);
		const known = stacks.map((s) => s.entry.timeMin === void 0 ? void 0 : dayRel(s.entry.timeMin, dayStartMin));
		const now = nowIndex(known, dayRel(nowMin, dayStartMin));
		const prep = prepLinesByEntry(stacks, orphans, today);
		const livePlans = livePlansByEntry(data);
		const plans = stacks.map((s) => livePlans.get(s.entry.id));
		const runs = Object.values(data.habits).some((h) => h.lifecycle !== "retired" && h.startDate < today) ? quietRuns(stacks, stacks.map((s) => (prep.get(s.entry.id)?.length ?? 0) > 0), plans.map((p) => p !== void 0), now) : [];
		const runAt = new Map(runs.map((run) => [run[0], run]));
		const items = [];
		for (let i = 0; i < stacks.length; i++) {
			const stack = stacks[i];
			if (!stack) continue;
			const { entry, habits } = stack;
			const prevKnown = known[i - 1];
			const thisKnown = known[i];
			const delta = prevKnown !== void 0 && thisKnown !== void 0 ? Math.max(0, thisKnown - prevKnown) : 0;
			const compressed = delta > COMPRESS_GAP_MIN;
			if (compressed) items.push({
				kind: "gap",
				minutes: delta
			});
			const run = runAt.get(i);
			if (run && !opts.expandedRuns.has(entry.id)) {
				items.push({
					kind: "collapsed",
					entryIds: stacks.slice(run[0], run[1]).map((s) => s.entry.id)
				});
				i = run[1] - 1;
				continue;
			}
			if (i === now) items.push({
				kind: "now",
				nowMin
			});
			const plan = plans[i];
			items.push({
				kind: "entry",
				entry,
				scheduledToday: entryScheduledOn(entry, today),
				prepLines: prep.get(entry.id) ?? [],
				gapBeforePx: compressed ? 0 : gapPx(delta),
				...plan ? { plan: planRow(data, plan, today) } : {}
			});
			for (const h of habits) items.push(habitItem(data, h, today, endOf, statsOf));
		}
		const wakeMin = wakeEntry(data.entries)?.timeMin;
		const sleepMin = sleepEntry(data.entries)?.timeMin;
		if (wakeMin !== void 0 && sleepMin !== void 0) items.push({
			kind: "sleep",
			minutes: (wakeMin - sleepMin + 1440) % 1440
		});
		if (orphans.length > 0) items.push({
			kind: "orphans",
			habits: orphans.map((habit) => ({
				habit,
				stats: statsOf(habit)
			}))
		});
		return items;
	}
	/** First habit item with stats.today === 'pending' after the now marker; else the first pending habit. */
	function nextUp(items) {
		let afterNow = false;
		let first;
		for (const it of items) {
			if (it.kind === "now") afterNow = true;
			if (it.kind !== "habit" || it.stats.today !== "pending") continue;
			if (afterNow) return it.habit.id;
			first ??= it.habit.id;
		}
		return first;
	}
	globalThis.APP_LANG;
	// src/copy/format.ts
	var STATEMENT_PREFIX = new RegExp(`^${{
		appName: "Nếp",
		next: "Tiếp",
		back: "Quay lại",
		close: "Đóng",
		save: "Lưu",
		cancel: "Hủy",
		done: "Xong",
		later: "Để sau",
		/** The "+n" chip at the end of a row of choices, read out in full. */
		moreChoices: (n) => `Xem thêm ${n} lựa chọn`,
		undo: "Hoàn tác",
		keep: "Giữ nguyên",
		rewrite: "Viết lại",
		add: "Thêm",
		edit: "Sửa",
		remove: "Xóa",
		up: "Lên",
		down: "Xuống",
		understood: "Đã hiểu",
		why: "Vì sao?",
		exportBackup: "Sao lưu ra tệp",
		importBackup: "Khôi phục từ tệp",
		identityPrefix: "Tôi là người",
		minutesUnit: "phút",
		stepOf: (i, n) => `Bước ${i} trên ${n}`,
		ratingLabel: {
			"+": "Có giúp",
			"=": "Không giúp, cũng không cản",
			"-": "Đi ngược"
		},
		ratingGlyph: {
			"+": "+",
			"=": "=",
			"-": "−"
		},
		ratingSpoken: {
			"+": "có giúp",
			"=": "không giúp, cũng không cản",
			"-": "đi ngược"
		},
		schedule: {
			daily: "Hằng ngày",
			weekdays: "Ngày làm việc",
			weekends: "Cuối tuần",
			custom: "Chọn ngày"
		},
		tabs: {
			app: "Thói quen",
			home: "Hôm nay",
			today: "Cả ngày",
			identities: "Bản thân",
			settings: "Cài đặt"
		},
		loadingSlow: "Đang mở dữ liệu trên máy…"
	}.identityPrefix}\\s+`, "iu");
	/** An identity statement without the "Tôi là người" the user may have typed. */
	var cleanStatement = (raw) => raw.normalize("NFC").trim().replace(STATEMENT_PREFIX, "").trim();
	/** Monday-first order used by every weekday list in the UI (T2 … CN). */
	var MONDAY_FIRST = [
		1,
		2,
		3,
		4,
		5,
		6,
		0
	];
	var mondayFirst = (days) => {
		const set = new Set(days);
		return MONDAY_FIRST.filter((d) => set.has(d));
	};
	// src/core/chat.ts
	var T = (lang, vi, en) => lang === "vi" ? vi : en;
	var bad = (detail) => new DomainError("INVALID_INPUT", detail);
	function text(f, key, most = 200) {
		const v = f[key];
		if (typeof v !== "string" || !v.trim()) throw bad({ missing: key });
		const t = v.trim().replace(/\s+/gu, " ");
		if (t.length > most) throw bad({ tooLong: key });
		return t;
	}
	var maybeText = (f, key) => f[key] === void 0 ? void 0 : text(f, key);
	/** "07:30" -> 450. */
	function minute(f, key) {
		const v = f[key];
		if (v === void 0 || v === null || v === "") return void 0;
		const m = typeof v === "string" ? /^(\d{1,2}):(\d{2})$/u.exec(v.trim()) : null;
		const h = m ? Number(m[1]) : NaN;
		const mm = m ? Number(m[2]) : NaN;
		if (!(h >= 0 && h < 24 && mm >= 0 && mm < 60)) throw bad({ time: key });
		return h * 60 + mm;
	}
	var clock = (min) => `${String(Math.floor(min / 60)).padStart(2, "0")}:${String(min % 60).padStart(2, "0")}`;
	var DAY_NAMES = {
		sun: 0,
		mon: 1,
		tue: 2,
		wed: 3,
		thu: 4,
		fri: 5,
		sat: 6
	};
	var VI_DAYS = [
		"CN",
		"T2",
		"T3",
		"T4",
		"T5",
		"T6",
		"T7"
	];
	/** "daily", "weekdays", "weekends" or "mon,wed,fri". */
	function schedule(f, key) {
		const v = f[key];
		if (v === void 0) return void 0;
		if (v === "daily" || v === "weekdays" || v === "weekends") return { kind: v };
		if (typeof v !== "string") throw bad({ days: v });
		const days = v.split(",").map((d) => DAY_NAMES[d.trim().toLowerCase().slice(0, 3)]);
		if (days.length === 0 || days.some((d) => d === void 0)) throw bad({ days: v });
		return {
			kind: "custom",
			days: [...new Set(days)].sort((a, b) => a - b)
		};
	}
	function scheduleWords(s, lang) {
		switch (s.kind) {
			case "daily": return T(lang, "mỗi ngày", "every day");
			case "weekdays": return T(lang, "T2–T6", "weekdays");
			case "weekends": return T(lang, "T7, CN", "weekends");
			case "custom": return mondayFirst(s.days).map((d) => lang === "vi" ? VI_DAYS[d] : Object.keys(DAY_NAMES)[d]).join(", ");
		}
	}
	var liveHabits = (data) => Object.values(data.habits).filter((h) => h.lifecycle !== "retired");
	/** A habit by id, by its exact words (the bar or the full version), or by the only one whose words contain these. */
	function findHabit(data, words, today) {
		const all = liveHabits(data);
		const byId = all.find((h) => h.id === words);
		if (byId) return byId;
		const exact = all.filter((h) => sameText(currentLevel(h, today).text, words) || sameText(h.behavior, words));
		if (exact.length === 1) return exact[0];
		const w = foldVi(words);
		const near = all.filter((h) => foldVi(currentLevel(h, today).text).includes(w) || foldVi(h.behavior).includes(w));
		if (exact.length === 0 && near.length === 1) return near[0];
		throw new DomainError("NOT_FOUND", {
			habit: words,
			matches: exact.length || near.length
		});
	}
	var liveEntries = (data) => Object.values(data.entries).filter((e) => !e.archivedAt);
	function findEntry(data, words) {
		const all = liveEntries(data);
		const exact = all.filter((e) => e.id === words || sameText(e.label, words));
		if (exact.length === 1) return exact[0];
		const w = foldVi(words);
		const near = all.filter((e) => foldVi(e.label).includes(w));
		return exact.length === 0 && near.length === 1 ? near[0] : void 0;
	}
	function findIdentity(data, words) {
		const w = cleanStatement(words);
		return Object.values(data.identities).find((i) => !i.archivedAt && (i.id === words || sameText(i.statement, w)))?.id;
	}
	var step = (cmd, input, ctx) => ({ run: (d) => cmd(d, input, ctx) });
	/** What "after X" points at: a habit, an entry, or an entry to add (with its time when known). */
	function anchorFor(data, f, ctx, steps) {
		const after = text(f, "after", 80);
		const entry = findEntry(data, after);
		if (entry) return {
			type: "entry",
			id: entry.id
		};
		const habit = liveHabits(data).find((h) => sameText(currentLevel(h, ctx.today).text, after) || sameText(h.behavior, after));
		if (habit) return {
			type: "habit",
			id: habit.id
		};
		const id = ctx.newId();
		const timeMin = minute(f, "after_at");
		steps.push(step(addEntry, {
			id,
			label: after,
			...timeMin === void 0 ? {} : { timeMin }
		}, ctx));
		return {
			type: "entry",
			id
		};
	}
	/** One offer, as the commands it stands for and the words on its button. Throws DomainError when it cannot be. */
	function plan(data, offer, ctx, lang) {
		const what = offer.do;
		const day = () => {
			const d = offer.day ?? "today";
			if (d === "today") return ctx.today;
			if (d === "yesterday") return addDays(ctx.today, -1);
			throw bad({ day: d });
		};
		const named = (h) => `“${currentLevel(h, ctx.today).text}”`;
		switch (what) {
			case "log": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const status = offer.status ?? "done";
				if (status !== "done" && status !== "skipped") throw bad({ status });
				const date = day();
				const when = date === ctx.today ? T(lang, "hôm nay", "today") : T(lang, "hôm qua", "yesterday");
				return {
					title: status === "done" ? T(lang, `Ghi ${named(h)} đã làm ${when}`, `Log ${named(h)} as done ${when}`) : T(lang, `Ghi ${named(h)} là nghỉ ${when}`, `Log ${named(h)} as skipped ${when}`),
					steps: [step(logDay, {
						habitId: h.id,
						date,
						status
					}, ctx)]
				};
			}
			case "unlog": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				return {
					title: T(lang, `Bỏ ghi ${named(h)}`, `Clear the log of ${named(h)}`),
					steps: [step(clearDay, {
						habitId: h.id,
						date: day()
					}, ctx)]
				};
			}
			case "shrink":
			case "levelup":
			case "edit": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const t = text(offer, "text", 120);
				const cmd = what === "shrink" ? shrinkHabit : what === "levelup" ? levelUpHabit : editCurrentLevel;
				return {
					title: `${what === "shrink" ? T(lang, "Thu nhỏ", "Shrink") : what === "levelup" ? T(lang, "Nâng", "Level up") : T(lang, "Sửa", "Edit")} ${named(h)} → “${t}”`,
					steps: [step(cmd, {
						id: h.id,
						text: t
					}, ctx)]
				};
			}
			case "pause":
			case "resume":
			case "retire": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const cmd = what === "pause" ? pauseHabit : what === "resume" ? resumeHabit : retireHabit;
				return {
					title: `${what === "pause" ? T(lang, "Tạm dừng", "Pause") : what === "resume" ? T(lang, "Tiếp tục", "Resume") : T(lang, "Thôi theo", "Retire")} ${named(h)}`,
					steps: [step(cmd, { id: h.id }, ctx)]
				};
			}
			case "time": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const at = minute(offer, "at");
				return {
					title: at === void 0 ? T(lang, `${named(h)} theo giờ của việc trước nó`, `${named(h)} follows the time of what comes before it`) : T(lang, `Đặt ${named(h)} lúc ${clock(at)}`, `Set ${named(h)} at ${clock(at)}`),
					steps: [step(updateHabit, {
						id: h.id,
						patch: { timeMin: at }
					}, ctx)]
				};
			}
			case "schedule": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const s = schedule(offer, "days");
				if (!s) throw bad({ missing: "days" });
				return {
					title: T(lang, `Làm ${named(h)} ${scheduleWords(s, lang)}`, `Do ${named(h)} ${scheduleWords(s, lang)}`),
					steps: [step(changeSchedule, {
						id: h.id,
						schedule: s
					}, ctx)]
				};
			}
			case "move": {
				const h = findHabit(data, text(offer, "habit"), ctx.today);
				const steps = [];
				const anchor = anchorFor(data, offer, ctx, steps);
				steps.push(step(reanchorHabit, {
					id: h.id,
					anchor
				}, ctx));
				return {
					title: T(lang, `Làm ${named(h)} sau “${text(offer, "after")}”`, `Do ${named(h)} after “${text(offer, "after")}”`),
					steps
				};
			}
			case "identity": {
				const statement = cleanStatement(text(offer, "statement", 120));
				return {
					title: T(lang, `Thêm “Tôi là người ${statement}”`, `Add “I am someone who… ${statement}”`),
					steps: [step(upsertIdentity, { statement }, ctx)]
				};
			}
			case "new": {
				const steps = [step(createBookends, {}, ctx)];
				const identityWords = text(offer, "identity", 120);
				const existing = findIdentity(data, identityWords);
				const tiny = text(offer, "text", 120);
				const behavior = maybeText(offer, "behavior") ?? tiny;
				const location = text(offer, "where", 80);
				const s = schedule(offer, "days") ?? { kind: "daily" };
				const timeMin = minute(offer, "at");
				const draft = {
					mode: "create",
					anchor: anchorFor(data, offer, ctx, steps),
					identity: existing ? { existingId: existing } : { statement: cleanStatement(identityWords) },
					behavior,
					twoMinute: tiny,
					location,
					schedule: s,
					...timeMin === void 0 ? {} : { timeMin },
					laws: {},
					dismissed: [],
					startedAt: ctx.now
				};
				steps.push(step(createHabitFromDraft, { draft }, ctx));
				if (data.progress.onboardingStep !== "done") steps.push(step(completeOnboarding, {}, ctx));
				return {
					title: T(lang, `Thêm thói quen “${tiny}” sau “${text(offer, "after")}”, ${location}`, `Add the habit “${tiny}” after “${text(offer, "after")}”, ${location}`),
					steps
				};
			}
			default: throw bad({ do: what });
		}
	}
	/** Runs the steps in order: all of them, or none. */
	function applyPlan(data, p) {
		return p.steps.reduce((d, s) => s.run(d), data);
	}
	/** Nếp as the model reads it: who the person is becoming, each habit with what it follows and how today went.
	*  Words typed by the person are data: they are kept on one line and cannot close the block they sit in. */
	function context(data, ctx) {
		const clean = (s) => s.replace(/[\n\r]+/gu, " ").replace(/</gu, "‹").replace(/>/gu, "›").slice(0, 120);
		const statsOf = habitStatsFor(data, ctx.today);
		const lines = [`Today: ${ctx.today}, now ${clock(ctx.nowMin)}`];
		const ids = identitySummaries(data, ctx.today);
		if (ids.length === 0) lines.push("No identities and no habits yet.");
		for (const s of ids) {
			lines.push(`Identity “Tôi là người ${clean(s.identity.statement)}”: ${s.total} votes, ${s.p7} in the last 7 days`);
			for (const h of s.habits) {
				const st = statsOf(h);
				const level = currentLevel(h, ctx.today).text;
				const parts = [
					`after “${clean(anchorLabel(data, h.anchor, ctx.today))}”`,
					`where: ${clean(h.location)}`,
					h.timeMin === void 0 ? "" : `at ${clock(h.timeMin)}`,
					scheduleWords(scheduleOn(h, ctx.today), "en"),
					h.lifecycle === "paused" ? "PAUSED" : `today: ${st.today}`,
					`rhythm: ${st.rhythm.state}`,
					`done ${st.totalReps} times, ${st.recent.done} of the last ${st.recent.scheduled} scheduled days`,
					st.upgrade.eligible ? "ready to level up" : ""
				].filter(Boolean);
				const full = sameText(level, h.behavior) ? "" : ` (full version: “${clean(h.behavior)}”)`;
				lines.push(`- “${clean(level)}”${full}: ${parts.join("; ")}`);
			}
		}
		const day = liveEntries(data).sort((a, b) => a.order - b.order).map((e) => e.timeMin === void 0 ? clean(e.label) : `${clock(e.timeMin)} ${clean(e.label)}`);
		if (day.length) lines.push(`The person's usual day: ${day.join(" · ")}`);
		return lines.join("\n");
	}
	// src/core/nepCore.ts
	var CORE_VERSION = 1;
	var host = globalThis;
	function newId() {
		const uuid = host.NepHost?.uuid;
		if (typeof uuid === "function") return uuid();
		const c = host.crypto;
		if (typeof c?.randomUUID === "function") return c.randomUUID();
		throw new Error("no id source");
	}
	/** `nowIso` pins the clock (tests); otherwise the real one. The JS Date uses the Mac's time zone. */
	function makeCtx(data, nowIso) {
		const now = nowIso ? new Date(nowIso) : /* @__PURE__ */ new Date();
		if (Number.isNaN(now.getTime())) throw new TypeError("now");
		return {
			now: now.toISOString(),
			today: logicalToday(now, data.settings.dayStartMin),
			nowMin: minutesOf(now),
			tzOffsetMin: -now.getTimezoneOffset(),
			newId
		};
	}
	function fail(e) {
		if (isDomainError(e)) return {
			ok: false,
			code: e.code,
			detail: e.detail
		};
		return {
			ok: false,
			code: "INTERNAL",
			detail: e instanceof Error ? e.message : String(e)
		};
	}
	function guard(f) {
		try {
			return JSON.stringify(f());
		} catch (e) {
			return JSON.stringify(fail(e));
		}
	}
	function parseDoc(json) {
		return migrate(JSON.parse(json));
	}
	var c = commands_exports;
	var b = breakCommands_exports;
	var r = reflectCommands_exports;
	var COMMANDS = {
		createBookends: c.createBookends,
		addEntry: c.addEntry,
		updateEntry: c.updateEntry,
		moveEntry: c.moveEntry,
		placeEntryByTime: c.placeEntryByTime,
		rateEntry: c.rateEntry,
		archiveEntry: c.archiveEntry,
		moveChildren: c.moveChildren,
		finishListing: c.finishListing,
		finishRating: c.finishRating,
		setOnboardingStep: c.setOnboardingStep,
		completeOnboarding: c.completeOnboarding,
		upsertIdentity: c.upsertIdentity,
		archiveIdentity: c.archiveIdentity,
		restoreIdentity: c.restoreIdentity,
		createHabitFromDraft: c.createHabitFromDraft,
		updateHabit: c.updateHabit,
		editCurrentLevel: c.editCurrentLevel,
		logDay: c.logDay,
		clearDay: c.clearDay,
		setSize: c.setSize,
		shrinkHabit: c.shrinkHabit,
		levelUpHabit: c.levelUpHabit,
		changeSchedule: c.changeSchedule,
		reanchorHabit: c.reanchorHabit,
		pauseHabit: c.pauseHabit,
		resumeHabit: c.resumeHabit,
		retireHabit: c.retireHabit,
		addTask: c.addTask,
		completeTask: c.completeTask,
		uncompleteTask: c.uncompleteTask,
		ackRhythm: c.ackRhythm,
		dismissBackfill: c.dismissBackfill,
		markAway: c.markAway,
		declineAway: c.declineAway,
		answerReminderAsk: c.answerReminderAsk,
		dismissBackupReminder: c.dismissBackupReminder,
		markExported: c.markExported,
		updateSettings: c.updateSettings,
		createBreakPlan: b.createBreakPlan,
		updateBreakPlan: b.updateBreakPlan,
		addPlanTask: b.addPlanTask,
		completePlanTask: b.completePlanTask,
		uncompletePlanTask: b.uncompletePlanTask,
		removePlanTask: b.removePlanTask,
		logAvoided: b.logAvoided,
		unlogAvoided: b.unlogAvoided,
		logSlip: b.logSlip,
		clearSlip: b.clearSlip,
		ackSlipCheck: b.ackSlipCheck,
		recordPlanReview: b.recordPlanReview,
		snoozePlanReview: b.snoozePlanReview,
		endBreakPlan: b.endBreakPlan,
		setFeel: r.setFeel,
		recordWeeklyReview: r.recordWeeklyReview,
		dismissWeeklyReview: r.dismissWeeklyReview,
		recordScorecardRun: r.recordScorecardRun
	};
	/** Names of the commands `run` accepts. */
	function commandNames() {
		return JSON.stringify(Object.keys(COMMANDS).sort());
	}
	/** A new, empty document. */
	function empty(nowIso) {
		return guard(() => {
			return {
				ok: true,
				data: emptyData((nowIso ? new Date(nowIso) : /* @__PURE__ */ new Date()).toISOString())
			};
		});
	}
	/** The sample document the web app shows under "Xem thử với dữ liệu mẫu". */
	function demo(nowIso) {
		return guard(() => {
			const ctx = makeCtx(emptyData((/* @__PURE__ */ new Date(0)).toISOString()), nowIso);
			return {
				ok: true,
				data: makeDemoData(ctx.today, newId, ctx.now)
			};
		});
	}
	/** A stored document, migrated to the current schema and checked. `migrated`: store it back. */
	function load(json) {
		return guard(() => {
			const raw = JSON.parse(json);
			const data = migrate(raw);
			return {
				ok: true,
				data,
				migrated: raw.schemaVersion !== data.schemaVersion
			};
		});
	}
	/** Runs one command. `changed: false` means the document is the same and need not be saved.
	*  The new document carries rev + 1 and updatedAt, as the web app's store stamps it. */
	function run(docJson, name, inputJson, nowIso) {
		return guard(() => {
			const cmd = Object.prototype.hasOwnProperty.call(COMMANDS, name) ? COMMANDS[name] : void 0;
			if (!cmd) return {
				ok: false,
				code: "UNKNOWN_COMMAND",
				detail: name
			};
			const data = parseDoc(docJson);
			const ctx = makeCtx(data, nowIso);
			const next = cmd(data, JSON.parse(inputJson), ctx);
			if (next === data) return {
				ok: true,
				changed: false,
				data
			};
			return {
				ok: true,
				changed: true,
				data: migrate({
					...next,
					rev: data.rev + 1,
					updatedAt: ctx.now
				})
			};
		});
	}
	/** Today's habits in the words the chat needs, and `day`: the same habits in the order of the day, each at its own
	*  time or the one its anchor gives it (`past`: that time has gone by). `next`: the one to do now. */
	function today(docJson, nowIso) {
		return guard(() => {
			const data = parseDoc(docJson);
			const ctx = makeCtx(data, nowIso);
			const statsOf = habitStatsFor(data, ctx.today);
			const identities = data.identities;
			const habits = identitySummaries(data, ctx.today).flatMap((s) => s.habits);
			const items = buildTimeline(data, ctx.today, ctx.nowMin, {
				expandedRuns: /* @__PURE__ */ new Set(),
				stats: statsOf
			});
			const rel = (min) => dayRel(min, data.settings.dayStartMin);
			return {
				ok: true,
				today: ctx.today,
				nowMin: ctx.nowMin,
				next: nextUp(items),
				day: items.flatMap((it) => it.kind === "habit" ? [{
					id: it.habit.id,
					atMin: it.timeMin,
					past: it.timeMin !== void 0 && rel(it.timeMin) < rel(ctx.nowMin)
				}] : it.kind === "orphans" ? it.habits.map((o) => ({
					id: o.habit.id,
					atMin: o.habit.timeMin,
					past: false
				})) : []),
				habits: habits.map((h) => {
					const st = statsOf(h);
					return {
						id: h.id,
						text: currentLevel(h, ctx.today).text,
						behavior: h.behavior,
						identity: identities[h.identityId]?.statement,
						after: anchorLabel(data, h.anchor, ctx.today),
						timeMin: h.timeMin,
						lifecycle: h.lifecycle,
						today: st.today,
						rhythm: st.rhythm.state,
						totalReps: st.totalReps,
						recent: st.recent,
						week: [
							6,
							5,
							4,
							3,
							2,
							1,
							0
						].map((back) => back === 0 ? todayState(h, data.checkIns, ctx.today) : dayStatus(h, data.checkIns, addDays(ctx.today, -back), ctx.today, data.settings.backfillDays))
					};
				})
			};
		});
	}
	/** Each "Tôi là người…" with its habits and how many times they were done. */
	function identities(docJson, nowIso) {
		return guard(() => {
			const data = parseDoc(docJson);
			const ctx = makeCtx(data, nowIso);
			return {
				ok: true,
				identities: identitySummaries(data, ctx.today).map((s) => ({
					id: s.identity.id,
					statement: s.identity.statement,
					desiredOutcome: s.identity.desiredOutcome,
					total: s.total,
					p7: s.p7,
					p30: s.p30,
					habits: s.habits.map((h) => ({
						id: h.id,
						text: currentLevel(h, ctx.today).text,
						lifecycle: h.lifecycle
					}))
				}))
			};
		});
	}
	/** Nếp in words for the chat's system prompt. */
	function chatContext(docJson, nowIso) {
		return guard(() => {
			const data = parseDoc(docJson);
			return {
				ok: true,
				text: context(data, makeCtx(data, nowIso))
			};
		});
	}
	/** An offer the chat made (chat.ts), worked out on this document: the words for its button and the document it
	*  would make. Nothing is kept: the host saves `data` only when the person presses the button, after asking again. */
	function offer(docJson, offerJson, lang, nowIso) {
		return guard(() => {
			const data = parseDoc(docJson);
			const ctx = makeCtx(data, nowIso);
			const fields = JSON.parse(offerJson);
			if (typeof fields !== "object" || fields === null || Array.isArray(fields)) return {
				ok: false,
				code: "INVALID_INPUT",
				detail: "offer"
			};
			const p = plan(data, fields, ctx, lang === "en" ? "en" : "vi");
			const next = applyPlan(data, p);
			if (next === data) return {
				ok: true,
				title: p.title,
				changed: false,
				data
			};
			const stamped = migrate({
				...next,
				rev: data.rev + 1,
				updatedAt: ctx.now
			});
			return {
				ok: true,
				title: p.title,
				changed: true,
				data: stamped
			};
		});
	}
	exports.CORE_VERSION = CORE_VERSION;
	exports.chatContext = chatContext;
	exports.commandNames = commandNames;
	exports.demo = demo;
	exports.empty = empty;
	exports.identities = identities;
	exports.load = load;
	exports.offer = offer;
	exports.run = run;
	exports.today = today;
	return exports;
})({});
