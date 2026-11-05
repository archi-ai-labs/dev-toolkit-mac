# Nếp: v1 build spec (final)

This spec is the single source of truth for v1. Where it differs from the architecture document, the override is listed in §0. Everything else in that document applies unchanged.

## 0. Overrides of the architecture (and why)

| # | Architecture said | v1 does | Reason |
|---|---|---|---|
| 1 | Display face `@fontsource-variable/fraunces` + Be Vietnam Pro | **Be Vietnam Pro only**, weights 400/500/600 | Design rule: one family, boldness spent only on the tally. A serif display face is one of the banned generated defaults. |
| 2 | `stepOrder` has 6 steps, with `levers` as its own step | **5 steps**: `identity` (auto-skipped when exactly 1 identity exists), `behavior`, `tiny`, `anchor`, `review`. The Four Laws and motive are a collapsed section inside `review` | Mobile mustFix: the path from an entry is at most 7 taps. |
| 3 | `isLoggable` = today or yesterday | Any date in `[today − settings.backfillDays, today]`, default 7 | Behavior mustFix: unlogged must not mean not done. The user confirms both days before any missed-twice intervention. |
| 4 | Misses are never stored | A user-confirmed "Không làm" is stored as `CheckIn.status = 'missed'`. Unlogged days inside the backfill window are `unconfirmed` (derived). Unlogged days older than the window are implicit misses (derived) | Same mustFix. Confirmation needs a record. |
| 5 | `sinceDoubleMiss` metric | Removed. Replaced by `recoveries` ("Đã quay lại ngay sau khi lỡ: 4 lần") | Behavior mustFix: the old metric is a streak in disguise. |
| 6 | `votes(…, 7 \| 30 \| 'all')` | The headline is the cumulative count only (`votes`). Rolling counts become `pace()` and are labelled "Nhịp gần đây", never "phiếu" | Vote-window contradiction. |
| 7 | `reward` timeline item | Merged into the habit row's place line until checked | Visual mustFix: row height budget. |
| 8 | Rating labels "Giúp ích / Cản trở / Trung tính" | "Có giúp / Không giúp, cũng không cản / Đi ngược" | Neutral, consistent labels from the judges. |
| 9 | `APP_NAME` "Từng chút", prefix `ah:` | `APP_NAME = 'Nếp'`, `STORAGE_PREFIX = 'nep:'`, backup `kind: 'nep-backup'` | Product name is decided. |
| 10 | Memory-fallback copy "xuất bản sao lưu" | "Sao lưu ra tệp" / "Khôi phục từ tệp" everywhere | Copy mustFix: "xuất bản" means publish. |
| 11 | `withoutFail`, `decisive` on entries | Removed. Ranking uses the schedule instead (a daily entry counts as without fail) | Fewer fields, same signal. |
| 12 | `accumulation.weeklyReps` bar strip | Removed. The habit sheet shows a tally block instead | One memorable element. |
| 13 | Bottom nav "Ngày của bạn / Bạn đang trở thành / Cài đặt" | Tab labels **Ngày / Bản thân / Cài đặt**. Screen titles keep the long forms. "Về phương pháp" is reached from Cài đặt and from contextual "Vì sao?" links | Short labels fit 390px. Method cards stay one tap from the tools they explain. |

---

## 1. Product summary

- **Name:** Nếp. The word comes from *nếp sống* and *nề nếp*. It also means a crease: paper folded along the same line enough times holds that line by itself.
- **Primary job:** show me the day I already live, help me attach one small habit right after something I already do, and count every repetition as a vote for the person I am becoming.
- **Central metaphor:** the ô-li practice notebook in purple ink (*mực tím*). Children trace the same stroke until the hand does it alone.
- **The ONE memorable element: gạch phiếu (the tally).**
  - Each repetition draws one hand-feeling stroke in Mực tím on an ô-li grid.
  - Strokes are grouped Vietnamese vote-count style: four sides of a square, then a diagonal for the fifth. The square sits on the ô-li cells.
  - Strokes only add up. A miss draws nothing and nothing is ever erased.
  - Everything else in the app is quiet: no illustrations, gradients, badges or cards.
- **Color rule:** observed entries use only Mực and Chì. Mực tím appears only on what the user built (habit markers, tally, primary button, focus ring, "mới"). Over weeks, the day visibly gains purple.

---

## 2. Book concept coverage

| Concept (own words) | Where in the app | When |
|---|---|---|
| Habits Scorecard: list the day, then rate it without judging | Onboarding list + rate passes, Sửa ngày, entry sheet | v1 |
| Identity-based habits | Onboarding identity step, wizard identity step, home header line, Bản thân | v1 |
| Every action is a vote | Tally strokes, "+1 phiếu cho người …" line, Bản thân cumulative count | v1 |
| Systems over goals (no targets or end dates) | Wizard behavior step, outcome-warning heuristic | v1 |
| Habit loop (cue, craving, response, reward) | Habit sheet "Vòng thói quen", with the motive field as "Mong muốn" | v1 |
| Implementation intention (time + place) | Required place, inherited time, live sentence | v1 |
| Habit stacking | Anchor picker, "Thêm thói quen sau việc này", chaining after a consistent habit, derived position | v1 |
| Event cues ("Khi …") | `kind: 'event'` entries, sentence grammar "Khi …, tôi sẽ …" | v1 |
| Law 1: make it obvious | "Dễ thấy" field, which creates a one-time setup task | v1 |
| Law 2: make it attractive (temptation bundling, reframe) | "Hấp dẫn": a gated bundle line on the row, or a reframe "Tôi được … vì …" | v1 |
| Law 3: make it easy, Two-Minute Rule | Required two-minute version, "Dễ làm" prep line under an earlier entry, shrink in one tap | v1 |
| Law 4: make it satisfying | "Thỏa mãn" field, one-tap check with an immediate vote line | v1 |
| Habit tracking | One-tap check, dot calendar, tally | v1 |
| Never miss twice | Rhythm states, confirm-before-intervene, diagnosis block, recovery count | v1 |
| Standardize before you optimize | Upgrade offered only after 12 of 14 and 21 days on the level; "Làm nhiều hơn" is extra and never raises the bar | v1 |
| Motion vs action / one habit at a time | Pacing note on review, chaining gate (10 of 14) | v1 |
| 1% better compounding | "Về phương pháp" card, as a static illustration only | v1 |
| Results lag effort (plateau) | "Về phương pháp" card | v1 |
| Inversion of the four laws (breaking bad habits) | "Về phương pháp" card `bot` with the tool `Chọn việc muốn bớt`, and the break plan started by `Bớt việc này` on a '−' entry: cue and need, one-time changes that hide the cue or add a step, reframe and sentence to say out loud, replacement habit (Flow D, §13) | concept v1, tool v1.1 |
| Habit contract, accountability partner | "Kém thỏa mãn hơn" on the break plan, and the contract card shared as text through the system share sheet (§13.4 B4) | v1.1 |
| Avoidance tracking | "Vừa tránh được" on a plan row on Ngày, adding to a total that a slip never lowers; neutral slips and the two-slips check on the plan sheet (§13.4, §13.5) | v1.1 |
| Goldilocks rule / feel rating | Toast choices, Hôm nay on the habit sheet, Mức advice (§14) | v1.2 |
| Weekly review, Scorecard re-run diff | R1, S1–S3 (§14) | v1.2 |
| Decisive moments, social norms, experiments | Not in UI | later |

---

## 3. Navigation and routes

Routing uses **wouter 3.13 with `useHashLocation`**, with no query strings.
- Bottom tab bar on `/`, `/identities` and `/settings` only: **Ngày**, **Bản thân**, **Cài đặt**. The current tab has its icon and label in Mực tím (label 600) and a 56×30 Mực tím 22% pill behind the icon; the others are Chì, 500. 2026-10-24: Mực with a 24×2px mark on the top edge did not stand out.
- Tapping the current tab does nothing, except Ngày on `/` (2026-10-25, design "ngay-top"): it goes to the now line while that line exists and is out of view, else back to the top, so taps go back and forth (`requestTodayJump`, §4 T1 "Moving around the day"). The tab's look does not change. A sheet over Ngày is modal, so the bar cannot be tapped while one is open.
- Onboarding, wizard, about, review and re-run screens are full-screen with no tab bar.
- Sheets are routes rendered over `TodayScreen` as `<dialog>`. Every sheet is a history entry: browser back, Android back and iOS swipe-back close the top layer first. A home-screen app on iOS has no back swipe, so every sheet also has its own close button (2026-11-05, §4 T1a).
- A sheet opened by a deep link with no in-app history closes with `navigate('/', { replace: true })`.

| Route | Screen | Guard |
|---|---|---|
| `#/onboarding` | O1 Chào | Shown when `progress.onboardingStep !== 'done'` and the step is `welcome` |
| `#/onboarding/list` | O2 Kể lại một ngày | |
| `#/onboarding/identity` | O3 Bạn muốn trở thành người như thế nào | |
| `#/onboarding/rate` | O4 Đánh giá từng việc | |
| `#/onboarding/summary` | O5 Một ngày của bạn | |
| `#/` | T1 Ngày của bạn | If `onboardingStep !== 'done'`, redirect to that step's route |
| `#/entry/:id` | T1a Entry sheet (over T1) | Unknown id → `/` |
| `#/entry/:id/{bieu-tuong\|gio\|ten\|thu-tu}` | A page of the T1a sheet | As `#/entry/:id` |
| `#/habit/:id` | T1b Habit sheet (over T1) | Unknown id → `/` |
| `#/habit/:id/{tien-do\|muc\|meo\|bieu-tuong\|chinh}` | A page of the T1b sheet | Unknown id → `/`; another page name → `/` |
| `#/habit/:id/edit` | T1c Edit habit (full screen) | |
| `#/new/:step` | W Wizard: `identity`, `behavior`, `tiny`, `anchor`, `review` | No draft → `/`. Ratings neither finished nor deferred → `/onboarding/rate`. A step not in `visibleSteps(draft)` → first visible step |
| `#/identities` | T2 Bạn đang trở thành | |
| `#/identities/:id` | T2a Identity detail | |
| `#/settings` | T3 Cài đặt | |
| `#/settings/import` | T3a Khôi phục từ tệp | |
| `#/settings/reminder` | T3b Nhắc ghi lại | |
| `#/edit-day` | T4 Sửa ngày bình thường (reuses the list pass) | |
| `#/edit-day/rate` | T4a Đánh giá lại (reuses the rate pass) | |
| `#/about` | A Về phương pháp (card list) | |
| `#/about/:card` | A1 One card | |
| `#/break/pick` | B0 Chọn việc muốn bớt (v1.1, full screen) | The global onboarding guard |
| `#/break/new/:entryId/:step` | BW plan wizard (v1.1, full screen): `cue`, `levers`, `review` | Entry unknown or archived → `/`. A live plan on the entry → `/break/:planId`. Any other `canStartPlan` refusal → `/entry/:entryId`. No matching draft → unwind to `wizardBase`, or `/entry/:entryId` on a deep link. Unknown step → `cue` |
| `#/break/:id` | B1 plan sheet (v1.1, over T1), `id !== 'pick'` | Unknown id, or a plan whose entry is deleted → `/`. An ended plan opens read-only |
| `#/break/:id/{tien-do\|cach-bot\|thay-the\|chinh}` | A page of the B1 sheet | As `#/break/:id`. An ended plan shows its one read-only page |
| `#/break/:id/edit/:part` | B2 edit one part (v1.1, full screen): `who`, `cue`, `hide`, `attract`, `block`, `contract` | Unknown plan → `/`. Ended plan or unknown part → `/break/:id` |
| `#/break/:id/reflect` | B3 Nhìn lại (v1.1, full screen) | Plan not active, or review not due → `/break/:id` |
| `#/break/:id/contract` | B4 Thẻ cam kết (v1.1, full screen) | Ended plan → `/break/:id`. Neither partner nor consequence → `/break/:id/edit/contract`, or back to `/break/:id` when returning from its own `Sửa` |
| `#/review` | Redirect only (v1.2) | `canOpenReview(data, reviewWeek(today), today)` → `#/review/:week`. Otherwise → `/identities` with the toast "Khi thói quen đầu tiên đã có vài ngày, bạn sẽ nhìn lại tuần ở đây." |
| `#/review/:week` | R1 Nhìn lại tuần (v1.2, full screen) | `:week` is not a Monday `DateKey`, or `!canOpenReview(data, week, today)` → `/identities`, with no toast |
| `#/scorecard/again` | S1 Kể lại ngày (v1.2, full screen, the list pass in `rerun` mode) | The global onboarding guard |
| `#/scorecard/again/rate` | S2 Đánh giá lại (v1.2, full screen, the rate pass in `rerun` mode) | No non-bookend entry → `/scorecard/again` |
| `#/scorecard/runs/:id` | S3 Ngày bình thường đã đổi thế nào (v1.2, full screen) | Unknown run → `/identities` |

The break routes, their matching order in the Switch and their history rules are specified in §13.2. Every redirect there uses `replace`.

The v1.2 routes and their history contract (`reviewBase`, `rerunBase`, the S3 exit) are specified in §14.2. They are checked once on mount, every redirect uses `replace`, and none of them is part of the TodayScreen group (`/`, `/suggest`, `/entry/:id`, `/habit/:id`, `/break/:id`).

The non-route full-screen states come from `appStore.status`: `recovery` and `readOnly` replace the whole UI.

---

## 4. Screens

Global rules:
- **Column:** `max-width: 430px; margin-inline: auto`, 16px gutters, no horizontal scroll, `100dvh`, safe-area padding.
- **Buttons:** the primary button is full width inside the gutters, 52px tall, Mực tím fill, Trang text, radius 12. It never carries an arrow.
- **Disabled primary:** it keeps `aria-disabled="true"`, stays tappable, and a tap shows an inline error under it that says what is missing.
- **Text:** every label is sentence case and left-aligned.
- **Hit areas:** 44px minimum. Check controls are 48px.
- **No loading screen.** Until hydrate finishes, only the body background renders. If hydrate takes longer than 1000ms, a centered Phụ-size line appears: "Đang mở dữ liệu trên máy…".

**Onboarding drawings and motion** (2026-10-26). The five steps read as a short walk, not a form: each has a flat drawing and a small movement that points at the answer.
- **Drawings** live in `features/onboarding/art.tsx`, flat filled shapes, no outlines and no stick figures. `Screen` takes `art`, a drawing between the header and the title, 12px above it; it is `aria-hidden` and carries no text. Colours are the `--art-*` tokens in `tokens.css` (violet, sun, leaf, ink, rice grain, hills, dawn and night skies, glass …), with light and dark values. No drawing shows a person, so none says a gender.
- **Motion** plays once when a drawing appears. Only small idle touches repeat, and only while the screen waits for an answer: stars, chimney smoke, the alarm clock, the waving arm, the dream cycle, the jars' bob. `transform-box: fill-box` turns each part about itself; a CSS transform replaces the SVG `transform` attribute, so tilted parts sit inside a wrapping `<g>`.
- **Reduced motion** shows the final frame: no movement, no ringing lines, no floating "z", no confetti, the first dream standing still, no typed example, and the card does not fly (the next one comes at once).
- **Short screens** (`max-height: 700px`, e.g. 320×640 or 375×667) keep each step's field or card above the fold: a drawing is at most 112px tall, centred, and O4's deck shrinks with the height (below 760px the card's icon is 44px and its name Thân 600; below 700px 36px and Phụ 600, over 44px jars).
- **Step header** (2026-10-27; before, a progress bar). O2, O3 and O4's card mode number the three steps instead: `StepHeader numbered` draws 24px circles 1, 2, 3 joined by dotted Mực tím lines, between `‹ Quay lại` and the right-hand link. Done steps are Mực tím nhạt filled with a Mực tím number, the current one Mực tím filled with a Trang number, the ones ahead outlined; the last is leaf green (`--art-leaf-deep`) until it is reached. The row keeps the progress bar's `role="progressbar"` and "Bước {i} trên 3". The same three numbers sit on O1's wave, so the header says where on that walk one is.

### O1 Chào (`#/onboarding`)

```
┌──────────────────────────────────────────────┐
│                                              │
│       (dawn: hills, a house, the sun rising) │  DawnArt, max 340px
│ Bắt đầu từ chính ngày của bạn                │  Câu hỏi 28/38 600
│ Mất khoảng 3 phút.                           │  Thân
│                                              │
│   (1)  ∿∿∿∿∿∿∿  (2)  ∿∿∿∿∿∿∿  (3)            │  34px numbered marks on a dotted wave
│ Kể lại      Bạn muốn trở     Gắn thói        │  Phụ nhỏ, centred, wrapping
│ một ngày    thành ai         quen nhỏ        │  in their columns
│                                              │
│ [iOS, not standalone only]                   │
│ Trên iPhone, hãy thêm Nếp vào màn hình chính │
│ trước khi bắt đầu. Dữ liệu trong Safari và   │
│ trong ứng dụng ở màn hình chính được giữ     │
│ riêng.                                       │
│ 1. Chạm nút Chia sẻ ở thanh dưới của Safari. │
│ 2. Chọn “Thêm vào Màn hình chính”.           │
│ 3. Mở Nếp từ màn hình chính.                 │
│ Tôi vẫn dùng trong Safari                    │  text button
│                                              │
│ [        Bắt đầu kể lại một ngày           ] │  primary
│ Khôi phục từ tệp                             │  text button
│ Xem thử với dữ liệu mẫu                      │  text button
└──────────────────────────────────────────────┘
```

- **iOS block.** It is shown when `isIOS && !navigator.standalone && !matchMedia('(display-mode: standalone)').matches`.
  - While it is shown, the primary button is replaced by a text button "Tôi vẫn dùng trong Safari".
  - Tapping that link hides the block and restores the primary button.
- **"Khôi phục từ tệp"** opens `#/settings/import` in onboarding mode. A successful import sets `onboardingStep = 'done'` and lands on `/`.
- **"Xem thử với dữ liệu mẫu"** switches to the demo profile and lands on `/`.
- **"Bắt đầu kể lại một ngày"** (2026-10-27; before, "Kể lại một ngày của tôi") creates the bookends, still without times (see O2), and sets `onboardingStep = 'list'`.
- **Drawing** (`DawnArt`, 2026-10-26): the moon fades as the sun rises behind the back hill (1.4 s), smoke curls from the house, and four moments of a day pop up along the path to it, a cup, a laptop, a bowl and a book, 300 ms apart; then a sprout grows by the door.
- **The three steps** (`welcome.path`, an `<ol>` named "Các bước"): Kể lại một ngày, Bạn muốn trở thành ai, Gắn thói quen nhỏ (2026-10-26: "Kể ngày" and "Người muốn thành" did not read as Vietnamese), each under a 34px Mực tím circle with its number 1, 2, 3 (2026-10-27; before, an icon each: the numbers come back in each step's header; the last one leaf green), joined by a dotted wave (2026-10-26; before, a straight dashed line) that runs from the first mark's centre to the last, two waves crossing the middle mark, scaled evenly with the width. From 1.1 s the wave draws itself left to right in 1 s, and each mark bounces in (with its name fading in) as the line reaches it: 1.1 s, 1.6 s, 2.1 s. Then a small Mực tím nhạt light runs along the wave in 3 s, passing under the middle mark, every 4 s while the screen waits. Names wrap balanced over their lines. Reduced motion: the wave and the marks are there at once, no light. The body was cut to "Mất khoảng 3 phút." since the steps say the rest.

### O2 Kể lại một ngày (`#/onboarding/list`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ (1)·························(2)··········(3) │  numbered, "Bước 1 trên 3"
│ Kể lại một ngày bình thường, từ lúc thức dậy │  28/38
│ Mỗi dòng một việc, chưa cần đánh giá.        │  Phụ
│                                              │
│ 06:30  Thức dậy                              │  bookend (role wake)
│ 06:45  Đánh răng                             │
│        Pha cà phê                            │
│ 07:30  Ăn sáng                               │  ← caret row highlighted
│   Việc mới sẽ nằm sau “Ăn sáng”              │  Phụ, Mực tím
│ 23:00  Đi ngủ                                │  bookend (role sleep)
│ 4 việc                  ( Xong, kể hết rồi ) │  count, hint; small pill
├──────────────────────────────────────────────┤
│ Gợi ý để nhớ lại:                            │
│ (Ra khỏi nhà)(Uống cốc nước)(Tắm)  (+16)     │  1 line; "+n" opens the sheet
│ [ Việc tiếp theo, ví dụ: Đánh răng        ]  │  input 17px, pinned
│ Nhớ giờ thì gõ luôn: 6h45 đánh răng          │
└──────────────────────────────────────────────┘
```

Opening, before the day is told (2026-10-25):

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại   (1)···········(2)···········(3) │
│ Kể lại một ngày bình thường, từ lúc thức dậy │
│ Mỗi dòng một việc, chưa cần đánh giá.        │  Phụ
│                                              │
│▌[--:--] Thức dậy                             │  asked: violet bar, dashed violet box, 600
│ [--:--] Đi ngủ                               │  dashed Chì box; no caret line, count, hint or Xong
├──────────────────────────────────────────────┤
│ Mấy giờ bạn thức dậy?                        │  Mực 16/24 600, names the group
│ ( 05:30 )  ( 06:00 )  ( 06:30 )              │  3 equal columns, 44px tall
│ ( 07:00 )  ( 07:30 )  ( 08:00 )              │
│ [ Giờ khác, ví dụ: 6h20                   ]  │  hidden label "Giờ thức dậy"
└──────────────────────────────────────────────┘
```

**Behavior**
- **Bookends.** On entering, two entries are created when missing (`createBookends`), without a time (2026-10-25: the old preset 06:30 and 23:00 were times nobody chose, and fed the sky and "Ngủ khoảng …" on Ngày):
  - "Thức dậy" with role `wake`, order 1000;
  - "Đi ngủ" with role `sleep`, order 1_000_000.
  - They cannot be deleted or moved. Tapping either one edits its label and time.
  - A bookend without a time shows "--:--" in a 1px dashed box in the time column (Chì mờ `--color-spine`; Mực tím while it is the one asked about), and its row is read "Thức dậy, chưa có giờ". Sửa ngày and S1 show the same mark for an old backup and never ask.
- **Opening questions** (onboarding only, 2026-10-25). Until both bookends have a time, the footer asks for them, one at a time; the state is read off the data, so a reload half-way asks the next one, and a user who had 06:30 and 23:00 from an older build is not asked.
  - "Mấy giờ bạn thức dậy?" over a grid of six time chips (`ChipRow layout="grid"`: three equal columns, 44px tall, the question in Mực 16/24 600 names the group): 05:30, 06:00, 06:30, 07:00, 07:30, 08:00. Then "Mấy giờ bạn đi ngủ?" with 22:00, 22:30, 23:00, 23:30, 00:00, 00:30, which the footer's live region reads out. One tap answers; there is no Tiếp.
  - The two grids share their buttons (keyed by position, so focus stays on the cell), so a chip tapped within 400 ms of the last one is ignored, and a held Enter counts once: a double tap on 06:30 must not set the bed time to the 23:00 that took its place.
  - The input takes any other time: hidden label "Giờ thức dậy" / "Giờ đi ngủ", placeholder "Giờ khác, ví dụ: 6h20" / "… 23h15", no hint. Enter runs `parseClock`, which also reads "6 30", "6.30", "6h 30", "6 rưỡi" and, typed without diacritics, "11h dem". Unread ("sớm", or digits after the time as in "6 5") keeps the text and shows the Field error "Chưa đọc được giờ, thử gõ 6h20", which the footer's live region also reads out. Words after the time become a line at that time, first after Thức dậy for the wake question ("6h35 tắt báo thức"), last before Đi ngủ for the sleep one, where the caret stays on the line it was on. Words that name a bookend add no line: the asked one only takes the time ("6h20 thức dậy"), the other one takes it read as its own time and the open question is asked again ("11h đi ngủ" at the wake question sets Đi ngủ to 23:00).
  - A wake time earlier than `settings.dayStartMin` (04:00 by default) lowers it to that hour ("3h30" makes the day start at 03:00), or the wake time would count as the end of the day before and every later line would read "earlier than waking up".
  - While asking, the asked bookend carries the caret's bar and 600 label; the caret line, the counter, the gentle hint and `Xong, kể hết rồi` are hidden. The input is not focused on entry (the title is); the answer that completes both times focuses it, so the keyboard opens for the first line, except while the sample days below are offered (their title takes focus instead, 2026-10-28). A time just set shows in Mực tím for 0.6 s, then Chì; under reduced motion it stays Chì.
- **Input.** `enterkeyhint="next"`. Enter calls `parseTimedLine` then `addEntry` after the caret, clears the field and keeps focus. Empty input plus Enter does nothing. A timed line that names a bookend ("23h đi ngủ", "6h15 thức dậy"; for waking also "dậy", "ngủ dậy", "thức giấc", under the accent rule, so "7h dạy" is a line) sets that bookend's time instead of adding a line, without a prompt. Without a time it is an ordinary line.
- **Caret.** It starts after the wake entry. After each add, it moves to the new entry. The caret line "Việc mới sẽ nằm sau “{label}”" is hidden while a prompt is open under that row.
- **Tapping a row** expands it in place (row height grows, focus moves into it) with a bar of five equal buttons under it (2026-10-26; before, five text buttons that wrapped over two lines): an icon over a short name, 56px tall, on a Thẻ card the full width of the row (back over the time column). `Sửa` (pencil), `Lên` (arrow up), `Xuống` (arrow down), `Thêm sau` (plus; read "Thêm sau việc này"), `Xóa` (trash, in `--color-danger`). The bar is a group named by the entry. A move that cannot be made (`Lên` right after Thức dậy, `Xuống` right before Đi ngủ) keeps its place, dimmed and `aria-disabled`, so nothing shifts under the finger; after a move, focus stays on the button just used.
  - `Thêm sau việc này` moves the caret.
  - `Sửa` turns the label into an input and adds a time input and a schedule segmented control (`Hằng ngày | Ngày làm việc | Cuối tuần | Chọn ngày`). The label and the time save on blur, and also when the editor goes while a field still has focus (Android back; 2026-11-06), without the order check then.
  - There is no long-press anywhere in the app, and the only drag is O4's card (2026-10-27), which a tap on a jar always does as well.
- **Chips** (2026-10-27; before, one row that scrolled sideways, where the chips off screen were never seen). One line over the input: the caret's part of the day first, then the rest of the day, as many as fit, and a dashed `+n` chip (read "Xem thêm {n} lựa chọn") for the others. The part follows the caret's time: the caret entry's time, or the last known time above it. Morning is before 11:00, work is 11:00 to 17:00, evening is after 17:00. Chips already added are hidden. Tapping a chip adds it after the caret with its defaults.
  - `+n` opens the sheet "Gợi ý để nhớ lại": every chip not yet added, under Buổi sáng, Giờ làm and Buổi tối, each chip once (one that fits two parts, like Pha cà phê, shows under the first), then `Xong`. It stays open for several picks; each one goes after the caret and leaves the sheet. A part with nothing left is left out.

| Chip | Defaults (location, schedule, kind) |
|---|---|
| Tắt báo thức | phòng ngủ, daily, action |
| Chuông báo thức reo | phòng ngủ, daily, event |
| Đánh răng | phòng tắm, daily |
| Uống cốc nước | bếp, daily |
| Pha cà phê | bếp, daily |
| Ăn sáng | bàn ăn, daily |
| Tắm | phòng tắm, daily |
| Ra khỏi nhà | cửa nhà, weekdays |
| Ngồi vào bàn làm việc | bàn làm việc, weekdays |
| Mở laptop | bàn làm việc, weekdays |
| Họp đầu ngày | văn phòng, weekdays |
| Ăn trưa | (none), daily |
| Gập laptop | bàn làm việc, weekdays |
| Hết giờ làm | văn phòng, weekdays, event |
| Về đến nhà | cửa nhà, weekdays |
| Thay quần áo | phòng ngủ, daily |
| Ăn tối | bàn ăn, daily |
| Rửa bát | bếp, daily |
| Sạc điện thoại | phòng ngủ, daily |
| Lên giường | phòng ngủ, daily |

- **Sample days** (`Ngày mẫu`, onboarding only, 2026-10-28). Under the list, while the day has fewer than 3 entries besides the bookends (and both have a time), a section "Hoặc bắt đầu từ một ngày mẫu" (Mục) with the lead "Điền sẵn rồi sửa cho giống ngày của bạn." holds four low tiles, two to a row: Đi làm văn phòng, Sinh viên, Làm việc ở nhà, Ở nhà chăm con. Each tile (Trang, `--radius-md`, 56px or taller) shows its icon (briefcase, school, laptop, kid) in a 32px Mực tím nhạt square beside its name in Phụ 600. With nothing told yet the end row is left out ("0 việc" says nothing and Xong cannot go on), so the four tiles sit above the footer at 375×812 without scrolling; from the first entry the end row is back above them.
  - The bed-time answer that brings the section in focuses its title rather than the input, so no keyboard covers the tiles; a tap on the input opens it. Without the section (Sửa ngày, S1, or a day already told) the input takes focus as before.
  - A tap adds the sample's entries the day lacks in one go (`sampleDayInputs` in `features/onboarding/sampleDays.ts`, each `addEntry` under one undo snapshot), moves the caret to the last one added, and shows "Đã thêm {n} việc của ngày “{name}”" with `Hoàn tác`, which removes them all. The section then hides, since the day has 3 entries or more; after `Hoàn tác` it is back.
  - Times: morning items count from the wake time ("Tắt báo thức" 5 minutes after it, "Ra khỏi nhà" 75), evening items back from the bed time ("Lên giường" 15 minutes before it), and the middle of the day keeps usual hours (Ăn trưa 12:00). Each timed item is at least 5 minutes after the one before it, so a late morning pushes the usual hours along; one that would reach bed time goes without a time. A few items have no time and follow the one above.
  - What the user already told stays: an item whose label is in the day (without accents or case) is left out, and the rest fall between the user's entries by time (an untimed entry counts as at the time above it; on a tie the user's entry comes first).
  - Each item takes its chip's location, schedule and kind when it is a chip, else its own location and daily or weekdays (classes, work at home, the school run). Nothing is rated: that is the user's call on O4.

- **Compound detection.** When the new label contains " và ", " rồi " or ",", an inline prompt appears under the new row:
  - Text: "Tách thành 2 việc: “Dậy” và “đánh răng”?" (the second part is capitalized when stored).
  - Buttons: `Tách` (600), `Giữ nguyên` (Chì), as on the time prompts. Helper: "Mỗi việc riêng là một chỗ có thể gắn thói quen mới."
- **Out-of-order time.** At most one question about the new or edited entry's time, checked in this order (by `dayRel`; 2026-10-25, before it the order prompt came first and could chain into the wake one):
  1. Earlier than the wake time (`beforeWake`): "Sớm hơn giờ dậy (06:30)." with `Dậy lúc 06:20`.
  2. Later than the sleep time (`afterSleep`): "Muộn hơn giờ ngủ (23:00)." with `Ngủ lúc 23:30`. "0h30" with bed at 23:00 is the same night; so is "3h" with the day starting at 04:00.
  3. Earlier than the nearest timed entry above (`outOfOrder`): "Sớm hơn việc ở trên (22:30)." with `Chuyển lên`.
  - The fix is a 600 Mực tím text button, `Giữ nguyên` a Chì one beside it (one row at 320px). `Dậy lúc` and `Ngủ lúc` set the bookend's time, then every fix runs `placeEntryByTime`. `Giữ nguyên` changes nothing.
  - When the line just typed (the caret) really moves, the caret goes back to the row above where it was, that row stays where it was on screen (the browser would otherwise follow the moved line up the list), and a success toast says "Đã xếp “Uống cốc nước” sau “Thức dậy”". A line that stays put keeps the caret and gets no toast. An edited line keeps the old behaviour: focus returns to its row.
  - The compound prompt comes first; its answer may lead to the time question, the one case of two questions for one line.
- **Counter.** "{n} việc", which excludes the bookends.
- **Gentle hint** under the counter when there are fewer than 8 entries: "Thường có 10 đến 20 việc, việc nhỏ cũng tính."
- **End row** (2026-10-26; before, a full-width primary under the hint, which took a lot of room and sat apart from the list): the counter and the hint on the left, and on the right a small primary pill "Xong, kể hết rồi" (44px, `--radius-full`, `Button size="sm"`). It needs at least 3 entries besides the bookends: until then it is dimmed (`aria-disabled`), and a tap shows under it "Kể thêm {n} việc nữa" with the number still missing. The pill drops under the text only when the row has no room for both. Sửa ngày (`Xong`) and S1 (`Tiếp`) end their list with the same row.
- **Lead** (2026-10-26): "Mỗi dòng một việc, chưa cần đánh giá." The old three sentences took four lines; what a habit attaches to is said on O1 and on O5.
  - On success: `finishListing`, `onboardingStep = 'identity'`.
- **Persistence.** Every add saves (debounced). Reopening the app resumes this screen with all entries.
- **Drawings and motion** (onboarding only, 2026-10-26):
  - While a bookend time is asked, the lead gives way to a bedroom (`RoomArt`): for waking, the sun peeks into the window and the alarm clock on the table wiggles with ringing lines every 3 s; for bed, the moon and stars, a lamp's glow, the clock at 11 and a floating "z".
  - Once both times are set, a **day strip** sits above the list: the sun at the left, the moon at the right, a straight dotted line between, small marks for 12h and 18h when they fall well inside the day, and one dot per listed entry at its place between waking up and bed (`dayRel`); an entry without a time sits just after the one above it. The newest dot pulses.
  - The open row lights its mark (2026-10-26): its dot grows, in Mực tím nhạt with a paper ring, a ring goes out twice, and a Mực tím pill over it says "{time} {name}" ("07:00 Tập thể dục"); near the sun or the moon the pill leans inward. A bookend's row rings its sun or moon. The strip is `aria-hidden`: the list says the same.
  - A tap on the strip opens the entry drawn nearest to it (the sun and the moon count, for the bookends) and brings its row into view. Morning dots crowd, so hitting one exactly is not asked for; keyboards use the list.
  - The empty input types its example out in the placeholder, "6h45 đánh răng", 110 ms a letter, twice with a pause, then stops; it only runs while nothing is listed and the field is empty.
  - A new row slides in, and a small spark flashes by the counter each time it grows.
- **Row icons** (every mode): a 24px column between the time and the name shows the entry's timeline icon (`IconGlyph`, `shownIcon`, the plain dot when none) at 14px, the sunrise and the moon for the bookends.

### O3 Bạn muốn trở thành người như thế nào (`#/onboarding/identity`)

- Numbered header "Bước 2 trên 3", with the text button `Để sau` at its right (2026-10-27; before, under the primary, which made the step scroll at 375×812).
- **Title:** "Bạn muốn trở thành người như thế nào?"
- **Lead:** "Một câu ngắn, sửa lại lúc nào cũng được." (2026-10-27; the three sentences before took four lines, and the drawing already says what the sentence is for.)
- **Field:** fixed prefix label **Tôi là người** followed by an input. Placeholder "đọc sách". A written statement ends in its dream (`DreamMark`, 28px, the same drawing as in the cloud: the chip's own, or the sparkle for words of one's own), so each field says which dream in the cloud is its own.
- **Chips** (wrapping, at most two lines; a `+n` chip shows the rest in place; a chosen chip is never folded away): "đọc sách", "giữ sức khỏe", "ngủ đủ giấc", "viết code cẩn thận", "học điều mới mỗi ngày", "dành thời gian cho gia đình". Each lit chip is one statement (2026-10-27; before, a chip filled the field touched last, and nothing showed which one that was):
  - An unlit chip fills the first empty field, or adds a field when every one is written. With three written it adds nothing and says under the chips "Đã đủ ba câu. Bỏ bớt một câu rồi chọn câu khác." (polite live region).
  - A lit chip takes its statement away: its field goes, or is emptied when it is the only one. A saved identity whose field goes this way is archived on Tiếp, as one cleared by hand.
  - A typed statement lights the chip it matches without accents or case ("Ngu du giac" lights "ngủ đủ giấc").
- **Outcome warning** (when `looksLikeOutcome` fires on blur or on Tiếp):
  - Text: "Câu này nghe giống một kết quả. Thử viết về người làm được điều đó, ví dụ: “Tôi là người vận động mỗi ngày”."
  - Buttons: `Viết lại`, `Giữ câu này`.
- **Two links on one row** under the chips: "Thêm một câu nữa" adds a second field, up to 3; "Thêm kết quả mong muốn" reveals a field with placeholder "giảm 5 kg trước Tết" ("(không bắt buộc)" was dropped: nothing on the step is required).
- **Primary** "Tiếp". With an empty statement it shows "Viết vài chữ sau “Tôi là người”, hoặc chọn Để sau."
- **`Để sau`** in the header skips. The rating question then uses the fallback. The footer holds only `Tiếp`.
- **On Tiếp:** `upsertIdentity` for each statement, `archiveIdentity` for each saved one cleared or taken away, `progress.identityAt`, `onboardingStep = 'rate'`.
- **On the header's Quay lại** (2026-11-06: what was typed was lost): the same writes without the outcome warning, then back to the list, so the step reopens with the statements and the outcome.
- **Drawing** (`DreamArt`, 2026-10-26): Hạt nếp, a grain of sticky rice with a sprout on its head and a smiling face (the app's name; a person in a hoodie read as a man), waves, with a thought cloud above. While the field is empty the cloud shows six dreams in turn, 1.5 s each, in the order of the chips (a book, a running shoe, the moon, a laptop with code, a bulb, a house with a heart), and the chip of the dream shown lights up with a Mực tím edge on the same clock. Once there is a statement the cycle stops and the cloud holds one dream per statement, in field order (2026-10-27; before, only the field touched last): one at full size, two side by side at 78%, three in a row at 62%, so the row stays inside the cloud. A new dream pops in and the others slide aside (320 ms; at once under reduced motion).
- **Room for three statements** (2026-10-27). The drawing gives up height as fields are added, so the fields, the chips and the links stay above `Tiếp`: its height is `clamp(88px, 100dvh − rest, 181px)`, where rest is everything else on the screen at 375px wide, 543px with one statement, 62px more per field and 90px more with the outcome field (44px back once three statements and the outcome field empty the link row). At 375×812 that is 181px for one or two statements, 145px for three, 99px for three with the outcome field. Below 88px the dreams would be too small to tell apart, so a short phone scrolls instead; the opened `+n`, the outcome warning and the "đủ ba câu" line also scroll.

### O4 Đánh giá từng việc (`#/onboarding/rate`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                    Việc 5 trên 14 │
│ ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬··········      │  "Bước 3 trên 3"
│ Việc này có giúp bạn thành người đọc sách?   │  22/30 600, sticky; the person in Mực tím
│                                              │
│ 06:30  Thức dậy                           =  │  compact list, Chì
│ 06:45  Đánh răng                          +  │
│ 06:50  Lướt điện thoại trên giường        −  │
│        Pha cà phê                         +  │
│ ▌07:30 Ăn sáng                               │  focused: Mực, 3px Mực tím bar
│ 07:45  Ra khỏi nhà                           │
│ …                                            │
├──────────────────────────────────────────────┤
│ [ +   Có giúp                              ] │  56px, Trang bg, 1px Chì border
│ [ =   Không giúp, cũng không cản           ] │
│ [ −   Đi ngược                             ] │
│ Quay lại   Bỏ qua   Thêm lý do               │  text buttons
│ Không phải ngày nào cũng có?                 │  text button
└──────────────────────────────────────────────┘
```

- **Question.** With an identity (2026-10-26): "Việc này có giúp bạn thành người đọc sách?", the people from `peopleParts` ("người đọc sách và người giữ sức khỏe"), their own words in Mực tím; the identity line under it is gone. `rate.question(people)` is the same sentence as one string. With no identity: "Về lâu dài, việc này có giúp bạn không?"
- **First-time note** (shown above the list until the first rating): "Không có đúng sai. Cùng một việc có thể tốt với người này và không tốt với người khác."
- **The three buttons** stay fixed in the bottom zone. A tap calls `rateEntry` and auto-advances after 200ms (immediately under reduced motion). The compact list scrolls the focused row to 40% height.
- **Text buttons:**
  - `Quay lại` moves focus to the previous row so it can be re-rated.
  - `Bỏ qua` leaves `rating: null` and advances.
  - `Thêm lý do` opens an inline input "Vì sao?" on the focused row. A rating given while the reason still has focus (a drag keeps it there) saves the reason first (2026-11-06).
  - `Không phải ngày nào cũng có?` opens an inline schedule segmented control for the focused row.
- The rating buttons form a `radiogroup` with the accessible name of the question. Each radio's name is its label text. The glyphs are `aria-hidden`.
- **End of list.** The primary button "Xem tổng kết" replaces the three buttons.
- **Jars** (every mode, 2026-10-26). The three answers sit side by side, each a jar over its label ("{glyph} {label}", the full `common.ratingLabel`, so the name read out is the words on screen), 132px or taller, `--radius-md`, a 1px border, a 2px Mực border when checked. A jar (64px wide) holds one small card per entry rated into it (up to 15 drawn, clipped by its outline) with the count on a paper label. The three differ in shape and colour, and none reads as a warning (2026-10-27; before, three alike, two of them Chì): '+' a tall violet jar with a cork and a sprout on it; '=' a low screw-top jar in Chì with a ribbed lid (`--art-lid`); '−' a round sand pot (`--art-sand`) with a cloth tied over its mouth. A new card drops in when a count grows. Each radio is described by "{n} việc" (`rate.jarCount`), from a hidden element outside the button. Before the first rating of the first run the jars bob one after another every 2.4 s. There is no pointer: it would lean the answer towards '+'.
- **One card at a time** (onboarding only, 2026-10-26). Instead of the list, the entry being asked is one card in the middle. Sửa ngày and S2 keep the list. The card area takes the free height, so the jars stay at the bottom of the screen.
  - **A playing card** (2026-10-27): portrait 112:158, 14px corners. Its top 62% is a sky for the entry's part of the day (`CardSky`): morning before 11:00 a pink dawn with the sun low, noon to 14:00 a blue sky with the sun high, afternoon to 18:00 orange with the sun sinking, then night with the moon and stars (each edge against the day's start, so 01:00 is still night). An entry without a time takes the part of the one before it. The time sits in one corner only, top left, in a pill (dark on night cards); the icon in a 52px disc on the seam (the sunrise and the moon for the bookends); the name under it, 17/21 600, two lines at most. The card keeps the same colours in both themes. The next two cards lean out behind it with their own skies.
  - **Size.** The deck is as wide as the height allows, `clamp(104px, (100dvh − 570px) × 112/158, min(208px, 56vw))`: 172px wide on a 375×812 screen, so the jars, the text buttons and the count fit without scrolling.
  - **Count.** "{i}/{n}" in Mực tím, Phụ nhỏ 600, centred under the deck (`aria-hidden`: the card's name is read as the question's subject). The header's "Việc {i} trên {n}" is only for Sửa ngày and S2.
  - **Drag** (the one drag in the app). The card follows the finger (`touch-action: none`, pointer capture) and leans with it, up to 14°, lifted by `--shadow-lift`. A jar under the finger, or up to 32px above it, lights up (Mực tím edge and tint) and its jar rises 4px. Let go over a jar and it rates the entry exactly as a tap would; let go elsewhere, or after less than 8px, and the card eases back. A tap on a jar stays the way for a single pointer and for screen readers.
  - A rating flies the card into its jar (420 ms: it shrinks, turns and fades, from where the drag left it) and lands with its jar's sound (§9 "Sound"), then the next card slides up; under reduced motion the next one comes at once. The reason and schedule panels open under the card.
- **Header link** "Để sau" sets `finishRating` with the unrated entries left null.
- **On finish:** `progress.ratedAt`, `onboardingStep = 'summary'`.

### O5 Một ngày của bạn (`#/onboarding/summary`)

2026-10-25: redrawn (design "tong-ket"). The three suggestions used to crowd around waking up, the only big
button was the way out, and the '−' entries were counted but never named.

```
┌──────────────────────────────────────────────┐
│ Một ngày của bạn                             │  Câu hỏi 28/38, focused on entry
│  [jar 6]      [jar 6]      [jar 3]           │  the O4 jars, poured again
│ + Có giúp    = Bình thường − Đi ngược        │  labels 13/18 Chì, aria-hidden row
│                                              │
│ Làm thói quen đầu tiên khi nào?              │  Mục 17/24 600, 32px under the tiles
│ ┌──────────────────────────────────────────┐ │
│ │ [ ] Sau khi uống cốc nước          ❦   › │ │  card: Thẻ fill, 12px corners, 64px+; sprout
│ │     06:20                                │ │  32px Trang icon tile, Mực tím chevron
│ └──────────────────────────────────────────┘ │
│ ┌──────────────────────────────────────────┐ │
│ │ [ ] Sau khi ăn trưa                    › │ │  one card per part of the day, 8px apart,
│ │     12:00                                │ │  in day order
│ └──────────────────────────────────────────┘ │
│ ┌──────────────────────────────────────────┐ │
│ │ [ ] Sau khi ăn tối                     › │ │
│ │     19:00                                │ │
│ └──────────────────────────────────────────┘ │
│ 9 việc khác                                  │  text button, 4px under the last card
│                                              │  24px of space, no rule
│ Bớt một việc đi ngược                      › │  ActionRow: no fill, 56px+
│ Lướt điện thoại trên giường, Lướt facebook   │  names 14/20 Chì, wrapping
│ sau bữa trưa, Xem youtube trên sofa          │
│ Xem ngày của tôi                             │  text button, end of content, not pinned
└──────────────────────────────────────────────┘
```

No header, no progress bar, no footer. At 375px the screen is about 600px tall and needs no scrolling.

- **Count jars** (2026-10-26; before, a number over each label). `ratingCounts` over the entries between the bookends (Thức dậy and Đi ngủ are never counted here, whatever their rating). Three equal columns: the O4 jar (64px) over "{glyph} {label}", the glyph and label from `common.ratingGlyph` and `today.entry.ratingShort`. The cards pour into each jar one after another (from 400 ms, 90 ms apart), and a few paper pieces fall once from the title over the jars (2.4 s) when anything is rated. With some entries unrated, a fourth tile "{n} Chưa đánh giá" follows; with nothing rated at all (`Để sau` on O4) it is the only tile, left-aligned, without a glyph. The row is `aria-hidden`; a visually hidden `vi.onboarding.counts(...)` sentence (the words on the rating buttons) is read instead. Labels wrap on a 320px screen, never cut.
- **Suggestions** (`AnchorSuggestions`, `useFirstHabitAnchors()` = `spreadFirstHabitAnchors(data, 3)`, §8.7). A sprout grows on the top edge of the first card (from 1.5 s) and the card nods once at 2.2 s: a place to start. Each of `top` is a `RowButton card`:
  - Icon: the entry's timeline icon (`shownIcon`, the plain dot when none), 18px in the 32px tile. The wake bookend shows its name's icon here, not the sunrise.
  - Name: `cueLead(kind, label)`, "Sau khi uống cốc nước" or "Khi chuông báo thức reo". It wraps, never cut.
  - Sub: the time "06:20". An entry not on every day adds how often, "07:45, ngày làm việc" (`today.entry.when`). A daily entry without a time has no sub. No reason line.
  - A tap finishes onboarding, then `useStartHabit()({ anchor })`: the wizard opens with the anchor prefilled (still changeable on its anchor step).
- **"{n} việc khác"** (`today.collapsed`, the same words as a collapsed run on Ngày) shows when `rest` is not empty. A tap removes it and lists `rest` under the cards as short rows like Ngày's: the time in a 48px Chì column, the icon at 20px in Chì, the name, a Chì chevron, 48px tall, no fill. Focus moves to the first row. A row taps like a card. The cards do not move.
- **No suggestions.** "Chưa có việc nào hợp để gắn vào." in Chì and a text button `Sửa ngày`, which finishes onboarding and opens `/edit-day` over Ngày (its `Quay lại` lands on Ngày).
- **Bớt một việc đi ngược.** Shown when an entry between the bookends is rated '−' (the rows of B0, §13.4). The sub names the first three in day order, joined by ", ", then "và {n} việc khác" from the fourth on. One such entry: the tap starts its plan (`useStartBreak(id)`, `/break/new/{id}/cue`). Two or more: it opens B0 (`/break/pick`), whose `Quay lại` lands on Ngày.
- **"Xem ngày của tôi"** is a text button at the end of the content. With no suggestion it becomes the primary button (Mực tím fill, full width, 52px).
- **Leaving this screen any way** (a card, a short row, `Sửa ngày`, the Bớt row, `Xem ngày của tôi`) sets `onboardingStep = 'done'` and `firstHabitPromptAt` first, and calls `navigator.storage?.persist?.()` once. The installed app (home screen) asks again at every launch of the real profile once onboarding is done, since a browser tab may have been refused (2026-11-05); `persist()` answers at once when already granted. Except for a suggestion, it replaces the route with `/`, then pushes what it opens, so Ngày is underneath.
- **Shared pieces.** `RowButton` (`ui/Layout.tsx`) takes `icon`, an 18px drawing in a 32px Trang tile with `--radius-sm` (the SheetPages page-item tile), and `card`: `--color-card` fill, `--radius-md`, 64px or taller, 8px/12px padding, a Mực tím chevron, and a slight shrink when pressed. Callers that pass neither are unchanged. `IconGlyph` takes an optional `size` (default 18). `ChipRow` chips take an optional `className` (O3's lit chip), and the icon set has `sprout`.

### T1 Ngày của bạn (`#/`)

**Geometry at 390px, right-handed.**

| Element | Position |
|---|---|
| Time column | x16–60, right-aligned, fixed-width box, 14/20 with `tabular-nums` |
| Spine | x80, 2px, `--color-spine`, `aria-hidden`. 2026-10-25: at x72 for a 10px node; moved so a 28px icon badge clears the time by 6px and the label by 8px |
| Entry mark | The entry's activity icon in a 28px badge centred on the spine (see "Entry icons" below), or a 10px filled Chì node when it has none. Hollow node, or a dashed badge ring, when not scheduled today |
| Entry label | x102–374, Thân 16/24 500, max 2 lines, then ellipsis; x102–270 on a row with "+ Thói quen" |
| "+ Thói quen" | Only on a day with no habit (empty state below): a 28px pill ending at x374, centred on the label's first line, 44px hit area |
| Rating | **Not drawn** (2026-10-24: a + = − beside every entry read as noise). It stays in the label's accessible name, "…, đánh giá: có giúp" |
| Habit branch | from the spine (12px curve) to the habit's node centred at x104: its activity icon, 14px On-violet on a 24px Mực tím disc (7.7:1), or a 6px Mực tím square when it has none (2026-10-25). The curve and the chain connector stop at the node's edge |
| Chain connector | habits chained after a habit share the column; a vertical 2px Mực tím connector at x104 joins their nodes. No indent at any depth |
| Habit card | `--color-card`, `--radius-md`, from x119 (3px clear of the disc) to the right edge, behind the label, its lines and the check |
| Habit label | x126–318, Thân 16/24 600, Mực |
| Habit lines | the lines under the label start at x126, max width 214px |
| Check control | visible 28px at centre x352; hit area 48×48 at x328–376 |
| Label hit area | x102–320, which opens the habit sheet. The 8px gap to the check hit area is dead space |

**Left-handed mode** (`settings.handedness = 'left'`) mirrors only the check control: it moves into the time column (visible centre x36, hit area x12–60). Habit rows show no time. Nothing else moves.

**Habit row height budget.** A row is the label plus at most 3 lines:
- **Line A (place line).** "ở bàn ăn." When a bundle exists and today is not done, it reads "ở bàn ăn. Sau đó được: lướt tin 5 phút". After check-off it becomes "Giờ bạn được: lướt tin 5 phút" in Mực. For 3s after check-off it is replaced by "+1 lần là người đọc sách" in Mực tím, which is also announced through `role=status`.
- **Line B (this week),** 24px: seven 8px dots, Monday first, Mực tím where the habit was done and today ringed in Mực, then "{n} lần" (`totalReps`) in Chì. One `role="img"` read as "Tuần này đã làm {k} ngày, tổng cộng {n} lần". Today's dot pops in after a check-off (none under reduced motion). It replaced the tally strip on ô-li and the word "phiếu" (2026-10-24).
- **Line C (rhythm line or the amber block).** The amber block may use up to 4 lines of text plus a row of buttons. It is the only exception, and it is shown only in `missedTwice`.
- **Task line.** Pending one-time tasks show on line C only when there is no rhythm line: "Chuẩn bị một lần: đặt sách lên bàn ăn" with a 44px checkbox.

```
┌──────────────────────────────────────────────┐
│ Thứ Năm, 22 tháng 10       ↓ (Bây giờ 07:40) │  Phụ, Chì; "Bây giờ" only with a now line
│ Tôi là người đọc sách, người giữ sức khỏe    │  22/30 600
│ và người viết code cẩn thận.                 │
│ ╭──────────────────────────────────────────╮ │  waiting tray: cards, 8px apart
│ │ Hôm qua chưa ghi (2)              Để sau │ │  backfill card, one day at a time
│ │ ◉ Hỏi vợ một câu về ngày                 │ │  the habit on its icon disc
│ │ [ Đã làm ] [ Nghỉ ] [ Không làm ]        │ │  44px secondary buttons
│ ╰──────────────────────────────────────────╯ │
│ ╭──────────────────────────────────────────╮ │
│ │ ✎ Thói quen mới                    › │ × │ │  draft card
│ │   Đang thêm dở                       │   │ │
│ ╰──────────────────────────────────────────╯ │
│                                              │
│ 06:30 ●  Chuông báo thức reo                 │
│       │                                      │
│ 06:32 ●  Lướt điện thoại trên giường         │
│       │                                      │
│ 06:50 ●  Đánh răng                           │
│ 07:00 ●  Pha cà phê                          │
│       ╰─■ Mở sách, đọc 1 trang  mới     ◯    │  pending
│         │ ở bàn ăn. Sau đó được: lướt        │
│         │ • ● ● • ◉ • •  23 lần              │  this week's seven dots, on the card
│         ■ Viết 1 dòng vào sổ            ◎    │  chained, pending after a miss
│           ở bàn ăn                           │
│           Hôm qua lỡ một lần, chuyện bình    │
│           thường. Hôm nay bản 2 phút là đủ.  │
│ 07:15 ●  Ăn sáng cùng gia đình               │
│ ───────── Bây giờ 07:40 ──────────────────── │  Mực tím 1px + label
│ 07:45 ●  Chạy xe đi làm                      │
│       ┊  5 việc khác                         │  collapsed run, 48px
│       ┊  5 tiếng                             │  compressed gap
│ 18:30 ●  Về đến nhà                          │
│       ╰─■ Trải thảm, giãn cơ 1 động tác ◯    │
│           ● • • • ◉ • •  14 lần              │
│           Đã lỡ hai lần theo lịch gần nhất.  │  amber block
│           Thường là do một trong hai điều:   │
│           thói quen đang hơi khó, hoặc tín   │
│           hiệu chưa đủ rõ.                   │
│           [ Giảm cường độ ] [ Đổi việc gắn vào]│
│           [ Tạm dừng ]                       │
│           Giữ nguyên, hôm nay tôi làm        │
│ 23:30 ☾  Đi ngủ                              │  moon in place of the node
│ ░░░░░░ Ngủ khoảng 7 tiếng ░░░░░░░░░░░░░░░░░░ │  8% Chì tint band, 56px
│                                              │
│ Thêm thói quen mới                           │  secondary button
├──────────────────────────────────────────────┤
│    Ngày          Bản thân          Cài đặt   │
└──────────────────────────────────────────────┘
```

**Week dots in the wireframe.** `●` is a day done, `•` a day not done, `◉` today (in the tray, `◉` is the habit's icon disc and `(2)` the yellow count). Each habit (label, lines and check) sits on its card, which the wireframe leaves out.

**Check control shapes.** Shape is the primary signal, the text line is secondary, and color is never the only cue. All shapes are 28px visible, centred in the 48px hit area.

| State | Shape |
|---|---|
| `pending` | Hollow circle, 2px Mực tím |
| `pending` after a miss (`missedOnce`, `missedTwice`) | Hollow circle plus a 6px filled Mực tím centre dot |
| `done` | Filled Mực tím circle with a Trang check |
| `skipped` | Hollow Chì circle with a diagonal slash |
| `notScheduled` | 8px filled Chì dot. Tappable: logs a bonus vote |
| `beforeStart` | Dotted Chì circle (2px dash). Tappable as a bonus vote |
| `paused` | Two 3×12px Chì bars. A tap opens the habit sheet |

**Header**
- Date line "Thứ Năm, 22 tháng 10", and at its right `↓ Bây giờ 07:40` while there is a now line ("Moving around the day" below).
- Identity line from `identityLine(activeIdentities)`, drawn in two colours by `IdentityText` (2026-10-24: one colour read as a slogan and hid which part was the user's): the fixed words ("Tôi là người", ", người", " và người", the full stop) in Chì 500, each statement the user wrote in Mực tím 700. It reads as one sentence. Tapping it goes to `/identities`. With no identity the line is omitted.
- There is no Scorecard tally and no counts in the header.

**Waiting tray** (2026-10-25, design "ngay-top": the four blocks above the timeline, each a sentence with up to three buttons, took about 700px of a 375px screen before the day began, and opening Ngày scrolls past them). `WaitingTray` sits between the header and the timeline: one card per thing that waits (`--color-card`, `--radius-md`), 8px apart, in this order, each only when it applies. With none there is no tray and no gap; the timeline starts under the identity line.
1. **Storage warning** (persistent, always first, never collapsed): an alert icon (18px, Mực) on a 32px Trang tile, the full sentence (Thân, Mực), and `Sao lưu ra tệp` (44px secondary) under it. When `storageKind === 'memory'`: "Dữ liệu hiện chỉ được giữ trong lúc ứng dụng còn mở. Hãy sao lưu ra tệp trước khi đóng." with `Sao lưu ra tệp`. When `saveState === 'error'`: "Chưa lưu được thay đổi gần nhất. Hãy sao lưu ra tệp để giữ dữ liệu." with `Sao lưu ra tệp`; the same sentence also comes as an error toast with `Sao lưu ra tệp` on whatever screen is open (AppShell, `useSaveErrorNotice`; 2026-11-06, it used to come only on Ngày), after any toast with actions has gone. When `storageKind === 'localstorage'` (IndexedDB did not open, so this session saves to the fallback): "Trình duyệt chưa mở được kho dữ liệu chính, nên thay đổi đang được lưu tạm ở chỗ khác. Hãy sao lưu ra tệp để giữ dữ liệu." with `Sao lưu ra tệp`. Only one shows, in that order. In the demo the backup still saves the real data (`exportBackup` never saves the sample), and the warning adds "Tệp sao lưu tạo từ đây chứa dữ liệu thật của bạn, không có dữ liệu mẫu." A save that starts failing mid-session also raises the save-error text as a toast with `Sao lưu ra tệp`, after any toast with actions that is showing (a check-off and its `Hoàn tác`) has gone.
2. **Away card** (2026-11-05: after ten days away, three habits meant 21 one-tap questions, and answering "Nghỉ" to all of them still left "Hai lần gần đây đều lỡ" on every habit). In the backfill card's place, never beside it, when `awaySpan` finds three or more days in a row just before today with nothing logged at all (no check-in of any habit, no avoided or slip of any plan) and one of them still waits for an answer or already counts as missed for an active habit. A day already paused for every active habit ends the stretch, so the day after `Tôi đi vắng` counts nothing twice. The stretch starts no earlier than the first active habit's start date and reaches back as far as the rhythm walks (3660 days), so it covers days the backfill window has already turned into misses and leaves no older silent day for "missed twice". Hidden when `progress.backfillDismissedOn === today` or `progress.awayDeclinedOn === today`. A 1px `--color-attention` rule round the card; a suitcase (18px, `--color-attention`) on a 32px Trang tile; "Vắng {n} ngày" (Thân 600, Mực) over "{13/10} đến {21/10} chưa ghi gì" (Phụ, Chì); then:
   - `Tôi đi vắng` (primary, full width): `markAway` turns the stretch into a past pause of every habit that is not retired (`{ from, to: today }`, from the habit's start date at the earliest, joined with any pause it touches; a habit paused now gets the part before its open pause began), with the undo label "Đã tạm dừng {n} ngày vắng" and that toast with `Hoàn tác`. A paused day counts neither as done nor as missed (§8.5), so nothing in the stretch is asked again and the rhythm walks past it; check-ins are untouched and the habit stays active. On the rows and in Tiến độ those days show as paused (T1b).
   - `Ghi từng ngày` (text): `declineAway` sets `progress.awayDeclinedOn = today`, and the backfill card takes the place for the rest of the day, with focus on its `Đã làm` and no scroll.
   - `Để sau` (text, Chì): `dismissBackfill`, as on the backfill card, hides both for today.
   - The other answers remove the card, and focus moves as after the backfill card's last answer. The away, backfill and reminder cards share one 400ms tap guard, so the second tap of a double tap never answers the card that moves up. The card counts as one waiting thing.
3. **Backfill card** (see Flow C). Hidden when there are no pending confirmations, when the away card shows, or when `progress.backfillDismissedOn === today`. One day at a time, the newest first, 12px padding:
   - Row 1, 44px: "Hôm qua chưa ghi", or "{Thứ Ba 20/10} chưa ghi" for an older day (Phụ 600, Chì); the number of days left in a 22px `--color-attention` pill when it is 2 or more (read "Còn 4 lần chưa ghi"); `Để sau` (text button) at the right edge.
   - Row 2: the habit's icon on a 24px Mực tím disc, as on its row (`shownIcon`; the 6px square when it has none), and its current level for that day (Thân 600, Mực, at most 2 lines).
   - Row 3: `Đã làm`, `Nghỉ`, `Không làm` (44px secondary, 8px apart, none filled: the three answers weigh the same) in a `role="group"` named by the full sentence, "Hôm qua chưa ghi: Mở sách, đọc 1 trang". On a 320px screen `Không làm` wraps to a second row.
   - One tap answers. The next day fades in where the answered one was (160ms, none under reduced motion), focus moves to its `Đã làm` and the count drops. Taps within 400ms of an answer are ignored, so the second tap of a double tap does not answer the next day. The last answer, or `Để sau`, removes the card, and focus moves to the next pending habit's check (else the day's first button), once the card has gone: the scroll to 40% is measured without it, since everything below moves up by its height. There is no `Xem thêm` on Ngày; R1 keeps the list.
4. **Reminder card** (2026-11-05), once: when the first non-retired habit is at least three days old, no `settings.reminderMin` is set and `progress.reminderAskedOn` is unset; never in the demo (`reminderAskDue`). The away card's layout without its yellow rule: a clock (18px, Mực tím) on a 32px Trang tile, "Nhắc ghi lại mỗi tối?" over the time, "22:30, trước giờ đi ngủ 30 phút" (or the time alone when it is not from the bed time), then `Đặt giờ nhắc` (primary, full width) and `Không cần` (text, Chì, centred). Either answer sets `progress.reminderAskedOn = today` (`answerReminderAsk`); `Đặt giờ nhắc` then opens T3b. Counts as one waiting thing.
5. **Draft card.** The saved create draft: a pencil (18px, Mực) on a 32px Trang tile; its name, what was typed (`twoMinute`, else `behavior`) or "Thói quen mới" (Thân 600, Mực); "Đang thêm dở" under it (Phụ, Chì); a Mực tím `›`. 64px tall. The card is one button that resumes the draft, read "Làm tiếp: Thói quen mới, Đang thêm dở". At its right edge, behind a 1px rule, a 44px Chì `×` named "Bỏ nháp" opens the dialog "Bỏ thói quen đang thêm dở?" with `Bỏ` and `Giữ`. `Bỏ` takes the card away with the dialog, and focus moves to the hidden title "Ngày của bạn", just above where the card was. A re-anchor draft is never shown here.
6. **Demo card,** last: it says where the user is, not something to do, so it does not count as waiting. An eye (18px) on a 32px tile, "Dữ liệu mẫu" (Thân 600), and a small secondary `Thoát` (named "Thoát dữ liệu mẫu") at the right. 56px tall.

The yellow counts on the backfill card and the pill widen `--color-attention` to "what still waits" (its note in `tokens.css`).

**Empty state** (2026-10-25, design "ngay-dau": the first Ngày folded 13 of the 17 entries just described into "{n} việc khác", while a three-line hint asked the user to tap them). When there are no active habits (the line sits under the waiting tray, not in it, and does not count as waiting):
- One line, "Chạm + để thêm thói quen đầu tiên." (Thân, Mực), in place of the old hint and its `Xem gợi ý` button.
- The whole day shows, with no "{n} việc khác" (§8.8 rule 5).
- The entries in `top` of `useFirstHabitAnchors()` (`spreadFirstHabitAnchors(data, 3)`, the same picks as O5's cards, §8.7; on the sample day Uống cốc nước, Ăn trưa and Ăn tối) carry a **"+ Thói quen"** pill on the right of their row: 28px tall, a 1.5px Mực tím edge over Mực tím 14% on the paper, Mực tím Phụ nhỏ 600, a 44px hit area, centred on the label's first line (y22; a bookend's at y31). It stays Mực tím in the day gone by. A marked row keeps 6.5rem (104px at the default text size, and more as the pill's text grows) clear on the right, so a long label wraps beside the pill and is cut after two lines (its full name is in the entry sheet).
- The pill is its own button beside the row's, with the accessible name "Thêm thói quen sau “Uống cốc nước”". A tap is `useStartHabit()({ anchor: { type: 'entry', id } })`, like `+ Thêm thói quen sau việc này` in the entry sheet: the wizard opens over Ngày with that entry prefilled on its anchor step. A day with only the bookends goes to `/edit-day` with the toast, and a draft with typed text first asks whether to continue it (`useStartHabit`).
- With nothing eligible, no row is marked and the line reads "Chạm “Thêm thói quen mới” ở cuối trang để bắt đầu." That happens only when Thức dậy is rated '−' (it is daily, so otherwise it is always eligible) and every other entry is '−', vague, under a live plan or not on every weekday. The line points at the foot button rather than at an entry: the sheet of a '−' entry offers `Bắt đầu bớt`, not `+ Thêm thói quen sau việc này` (2026-10-25: the design's "Chạm vào một việc để thêm thói quen đầu tiên." led to that dead end).
- On open the line takes focus (`tabIndex=-1`, no ring), so a screen reader starts there, unless a sheet is open over the day.
- The line and the pills go away with the first habit, and come back when the last active habit is deleted or retired.
- There is no suggestion sheet any more. The old `#/suggest` link is replaced by `#/`.

```
┌──────────────────────────────────────────────┐
│ Chủ nhật, 25 tháng 10                        │
│ Tôi là người giữ sức khỏe và người dành      │
│ thời gian cho gia đình.                      │
│ Chạm + để thêm thói quen đầu tiên.           │  Thân, Mực, focused on open
│ 06:20 ☀  Bắt đầu ngày                        │
│          Thức dậy                            │
│ 06:20 ◍  Uống cốc nước       ( + Thói quen ) │  pill: Mực tím edge and text
│ 06:35 ◍  Tắt báo thức                        │
│       ◍  Lướt điện thoại trên giường         │  every entry, no "{n} việc khác"
│ …                                            │
│ 12:00 ◍  Ăn trưa             ( + Thói quen ) │
│ ───────── Bây giờ 13:11 ──────────────────── │
│ …                                            │
│ 19:00 ◍  Ăn tối              ( + Thói quen ) │
│ …                                            │
│ Thêm thói quen mới                           │  secondary button, unchanged
└──────────────────────────────────────────────┘
```

**Timeline items** come from `buildTimeline` (§8):
- An entry row is one button that opens `/entry/:id`. Its accessible name is "06:50, Đánh răng, đánh giá: có giúp". An entry not scheduled today has its label in Chì and the name ends ", hôm nay không có".
- A habit row's accessible name is "Sau khi pha cà phê: Mở sách, đọc 1 trang".
- The check button carries `aria-pressed` and the name "Đã làm: Mở sách, đọc 1 trang".
- Prep lines show under their earlier entry in Phụ Chì: "Chuẩn bị: kẹp sẵn bút chì vào trang đang đọc". They have no control.
- **Now line.** "Bây giờ 07:40", shown only when bracketed (§8.3): a filled Mực tím label (`--color-on-violet`, Phụ 600, `--radius-full`), a 2px Mực tím line across the row, and a 14px Mực tím dot on the spine ringed in paper, which sends out a ring three times when it appears (4.8 s; none under reduced motion). 2026-10-24: a 1px line read as faint. After a jump to it the row takes focus (`tabIndex=-1`, a ring only for the keyboard), so a screen reader reads the time.
- **Entry icons** (2026-10-25, `activityIcon.ts`, `ui/activityIcons.tsx`). Each entry is marked on the spine by an activity icon: 16px in a 28px badge centred on the node's y22, a 1.5px ring, its paper face covering the spine. Ahead of now the ring and icon are Chì, in the day gone by Mực tím; an entry not scheduled today has a dashed ring. 73 icons in nine groups ("Ngủ nghỉ"; "Vệ sinh"; "Ăn uống"; "Vận động"; "Làm việc, học"; "Đi lại"; "Việc nhà"; "Giải trí"; "Tinh thần, gia đình"), drawn with the same pen as the app's icons; no icon is named like a group. The icon is the one the user picked on T1a (`entry.icon`); with none, the one the label names (`autoIcon`): the longest keyword found as whole words wins, then the one nearer the start ("Tắm cho con" is the child, not the shower; "Lướt mạng xã hội sau bữa trưa" is the chat bubble, not the meal). A label typed with diacritics must match a keyword's own ("Kiểm tra" is not "trà"), one typed entirely without them matches the folded keywords ("danh rang"), as in §8.4, except one-word keywords with diacritics: folded, they are other common words ("cúng" would be "cùng", "vẽ" would be "về"), so such a label matches them only inside a longer keyword ("di tam" is "đi tắm"). A label that names nothing, and an entry set to "Chỉ chấm tròn" (`'dot'`), keep the plain node, so no wrong picture is guessed. Plan rows (§13.5) carry the same mark, 2px lower with their label. Built habits carry the same icons on a Mực tím disc at the end of their branch (the geometry table above), picked on T1b or named by their two-minute text, then by their full behavior.
- **The day gone by** (`pastItems`). Rows above the now line, or every row once the day's last timed entry has passed, carry `.past` and `data-past`: their spine segment is Mực tím and 3px, entry icons and nodes are Mực tím and entry labels Chì; the sky over them is veiled (`--sky-veil`: paper at 30% in light, dark at 50% in dark, down to the middle of the now line; at 55% the light sky read as gone). The veil fades in over its first 44px, the sky's own fade, so no edge cuts across the sun's bloom. The rest of the day keeps Mực labels and the full sky, so what is left stands out.
- **Compressed gap.** For gaps over 120 minutes: a dotted spine segment with the label "5 tiếng" in Phụ Chì.
- **Collapsed run.** "{n} việc khác" (48px row), only once an active habit started before today (§8.8 rule 5). Tapping expands it for the session.
- **Sleep band.** "Ngủ khoảng 7 tiếng rưỡi", shown when both bookend times are known. Hours are "tiếng", never "giờ": "7 giờ rưỡi" reads as half past seven.
- **Bookends** start and end the day, so they are drawn larger (2026-10-25: an 18px icon on the bare spine read like any other row). "Thức dậy" shows a 22px half sun in `--color-amber-text` rising over its horizon line, its rays brightening; "Đi ngủ" a 22px moon in Mực tím rocking gently, with a 3px star twinkling beside it. Each sits in a 36px disc centred on the node's y22, tinted with its colour (20% amber, 22% Mực tím, over the paper) with a 2px ring of it; the icons keep 4.3:1 on the disc in light and 6.7:1 in dark. Over the label a tag in Chì, Phụ nhỏ 600, says "Bắt đầu ngày" or "Kết thúc ngày" (`aria-hidden`: the row keeps its name); the label is 17/24 600 in Mực, never dimmed by the day gone by, and the time is Mực 600, 4px further left to clear the disc. They move with the sky (below). The spine starts at the sun's centre and stops at the moon's. Bookends have no activity icon and no Biểu tượng page.
- **Sky** (2026-10-24, `DaySky`, `sky.ts`). Behind the timeline, edge to edge of the column, from 44px above "Thức dậy" to 44px below "Đi ngủ" (fading in and out there; the header and the foot keep the paper). Its colours follow the clock: `--sky-dawn` at waking up, `--sky-morning` 08:00, `--sky-day` 11:00, `--sky-afternoon` 15:00, `--sky-sunset` 17:30, `--sky-dusk` 18:15, `--sky-night` from 19:00 to going to bed; an hour outside the waking day is held at its end (a bed time after midnight counts as the same night). Each colour sits at the y where its hour falls between the timed entry rows (`[data-time]`), so the sky stretches with the day: "Thức dậy" is always at dawn and "Đi ngủ" at night. Every stop, and every mix between two, keeps `--sky-pencil` and Mực tím text at 4.5:1 or more; the timeline uses `--sky-pencil` as its Chì (a shade darker in light). Habit and plan cards stay on `--color-card`. Hours squeezed into a short stretch (a long gap shown as "10 tiếng") would pile several colours into a thin band: a colour closer than 32px (`MIN_STOP_PX`) to the one kept before it is left out, one at the same y takes its place, and night at going to bed always stays (2026-10-24: a thin red sunset band looked out of place; the dark dawn and sunset are plum, not wine red, for the same reason). No sky with fewer than two timed rows, or without both bookend times.
- **The scene** (2026-10-24: dots read as noise; the user asked for life). One kind per part of the day, placed by the clock and spaced along it: at waking up, the sun's warm bloom centred on the right of the first row, breathing slowly, with a small glare at its heart (`--sky-glow`, `--sky-glow-soft`, `--sky-glare`; no drawn rays: as even stripes, then as soft beams, they looked fake), and a band of mist drifting across the first rows (`--sky-mist`); 08:30–16:00, clouds crossing the width in their own layer, which lags the rows a little as the page scrolls (0.18 of the scroll around the clouds' middle, at most 60px; `--sky-cloud`, `--sky-cloud-opacity`); 16:30–18:00, a flock of three birds crossing with wings beating (`--sky-bird`); 18:00–19:30, fireflies glowing on and off (`--sky-firefly`); from 19:00 to just past going to bed, four-point stars twinkling (`--sky-star`) and a shooting star every 8 s (`--sky-shooting`); under "Đi ngủ", two faint hills (`--sky-hill`, `--sky-hill-2`, light enough that the sleep band's Chì and the foot's Mực tím keep 4.5:1). A part that shows at least 24px gets one or more of its kind (a day of few rows squeezes hours into a short stretch); a shorter one gets none. The scene, the bookend icons and the sun's rays move without end while `settings.skyMotion` is on (Cài đặt, "Cảnh chuyển động": the way to stop it, WCAG 2.2.2) and stay still when it is off or under reduced motion (`--sky-play`); a still scene still shows each thing, the flock mid-flight.
- **Sun and moon arc.** A 22px half circle on the column's right edge, centred between the top and the tab bar, over the rows but small enough to stay in the margin (only the noon rays reach a check circle, briefly), `aria-hidden`, no pointer events. 2026-10-24: at 30px under the cards it was hidden most of the time. It shows the hour at 40% of the viewport, the height Ngày opens on: from waking up to 18:00 the sun goes over the arc top to bottom, red and large low down, small and bright with long rays at the top (`--sun-rise`, `--sun-noon`, `--sun-set`); over its last 15 minutes it sets into the edge, and the moon (`--moon`) comes up and goes over the arc from 18:00 to going to bed. The part of the arc behind it is drawn in its colour, the rest dotted.
- **"Thêm thói quen mới"** at the foot: `startDraft({})`, then the wizard.
- **Foot, in order:** `Thêm thói quen mới`, the review offer (v1.2), the backup reminder row.

**Moving around the day** (2026-10-25, design "ngay-top": nothing led back to the current hour, the only floating pill went to the next habit, and tapping Ngày again did nothing).
- **`Bây giờ` beside the date** (`NowChip`): a 16px Mực tím arrow down, then "Bây giờ 13:11" drawn as on the now line (filled Mực tím, `--color-on-violet`, Phụ 600, 28px tall, `--radius-full`), at the right of the 44px date row, with a 44px hit area. On a 320px screen it wraps under the date, at the left. Hidden when there is no now line. A tap scrolls the now line to 40% of the viewport (instant under reduced motion) and focuses it. The time follows the minute.
- **The pill** (`JumpPill`): the one floating pill, fixed at the top, centred, as wide as its parts: frosted Trang (82%, blurred) with a 1px Mực tím 45% edge, `--radius-full`, `--shadow-float`. The pill and sheets are the only shadowed surfaces. Two parts, each its own 44px button, apart by a 1×24px rule:
  - `↑ 5`: a 16px Chì arrow up and what waits in the tray, counted in a 22px `--color-attention` pill (the storage warning, each day chưa ghi and the draft count one each; the demo none), read "Lên đầu trang, 5 việc đang chờ". Only once the tray is scrolled past (above the band) and something waits; a tray still below the band at the top of the page, under a tall header, is not up there. A tap goes to the top, as Ngày's tab does below.
  - `↓ Bây giờ 13:11`, the same `NowChip`, its arrow pointing up or down to the now line. Only while both the now line and the chip beside the date are out of view, so the two never show at once, and not while a smooth jump (the chip, the pill, Ngày's tab) is still scrolling: the page leaves the chip's band long before it reaches the now line's, and the part would show for most of the trip only to drop on arrival. The hold ends with `scrollend`, else after 1s where that event is missing.
  - Gone when neither part shows (at the top of the page nothing floats over the date), and while a toast shows. Not announced as it shows or hides. Positions come from IntersectionObservers: the tray and the now line count as in view inside a band clear of 72px at the top and 96px at the bottom; the chip, which sits in those top 72px, with the 96px at the bottom only. `quickNav` (in `waiting.ts`) picks the parts and is tested on its own; without IntersectionObserver (jsdom) the tray and the chip count as in view, so the pill does not show, and the screen's tests report positions through a stand-in observer. Each report is read from its latest entry, as several crossings can queue up before the callback runs.
  - It replaced "Tiếp theo: {twoMinute}" (2026-10-24), which pointed at the next pending habit: the now line sits just above that habit, and opening Ngày still scrolls to it. The tray is then out of view, so `↑ n` says that something waits up there.
- **Ngày's tab tapped again** on `/` (§3): to the now line while it exists and is out of view, else to the top: the page scrolls to 0 (instant under reduced motion) and the hidden title "Ngày của bạn" takes focus (`tabIndex=-1`). The next tap goes the other way. `useUIStore().todayJump` counts the taps, and only taps after the screen opened count.

```
┌──────────────────────────────────────────────┐
│          ( ↑ 5 │ ↓ Bây giờ 13:11 )           │  scrolled into the morning, above now
│ 06:50 ●  Đánh răng                           │
│ 07:00 ●  Pha cà phê                          │
```

**On open, or when the logical day changes:** scroll so that `nextUp` is at 40% height. If nothing is pending, scroll to the now line. If there is no now line, start at the top. The waiting tray is then out of view, and the pill's `↑ n` says what waits there. With no active habit, the first entry with "+ Thói quen" goes to 40% height instead (on the sample day the page stays at the top), else the top, never the now line: at 13:00 it would hide the morning, where the marks usually are. The empty-state line then takes focus. The scroll is instant under reduced motion.

**Toast.** At the top, under the safe area (inside an open sheet or dialog too), sliding in from above; `role=status`, 5s, or 10s with actions (or feel choices). 2026-10-24: at the bottom it sat on the tab bar and footers, and its one neutral colour did not say whether something worked. Every toast has a tone (`showToast({ tone })`, default `'success'`), shown by colour **and** a 20px icon before the text, so colour is never the only cue:
- `success` (most toasts: a check-off, a save, an undoable change): `--toast-success` green, white text and check icon (5.3:1).
- `error` (a save, backup, import, wipe, review or wizard step that failed; the save-error notice): `--toast-error` red, white text and alert icon (6.4:1 light, 5.9:1 dark).
- `info` (a notice that is neither: the daily cap, a redirect such as "Hãy kể lại ngày của bạn trước", the review offer put off, an update ready): the inverted Mực surface with the info icon.
- Actions and feel choices take the tone's text colour. While a toast shows, the jump pill (same place) steps aside.

The check-off and other toasts:
- After check-off: "Đã ghi: Mở sách, đọc 1 trang" with `Làm nhiều hơn` and `Hoàn tác`.
- After `Làm nhiều hơn`: "Đã ghi là làm nhiều hơn. Mức mỗi ngày vẫn là bản 2 phút."
- Re-tapping a done check undoes it directly, with the toast "Đã bỏ đánh dấu" and `Hoàn tác`.
- Check-off never changes row height. Line A swaps text inside a fixed line box.
- **Feel choices (v1.2, §14.4 "T1 check-off toast with choices").** When `feelAskDue(data, habit, today)` holds, the check-off logs with `askFeel: true` and the toast reads "Đã ghi: {action}. Hôm nay bạn thấy cường độ này thế nào?". A row of three toggles, `Nhẹ quá`, `Vừa sức` and `Nặng quá` (`role="group"` named by the question, `aria-pressed`), sits above `Làm nhiều hơn` and `Hoàn tác`.
  - It asks at most once a day across all habits and once a week per habit, never in a habit's first 7 days, and again after a level change. Bonus taps and backfill rows never ask.
  - A tap saves the feel through `setFeel`, extending the check-off's undo snapshot (`extendUndo`), so `Hoàn tác` still removes the check-in with its feel. Tapping the pressed choice clears it. A choice never dismisses the toast or restarts its timer, and the group hides once that check-in is no longer done.
  - After `Làm nhiều hơn`, the follow-up toast "Đã ghi là làm nhiều hơn. Hôm nay bạn thấy cường độ này thế nào?" carries the same choices.
  - The choices take the toast's text colour, with no violet. The three fit on one line at 320px (a 268px content box).

**Review offer (v1.2, §14.2).** A neutral `Banner` in the foot, after `Thêm thói quen mới` and before the backup reminder row, shown only while `reviewOffered(data, today, nowMin)` holds: from 17:00 on a logical Sunday ("Tuần này sắp qua. Bạn có thể dành khoảng một phút để nhìn lại.") and all day on a logical Monday ("Một tuần đã qua. Bạn có thể dành khoảng một phút để nhìn lại."), while the review week is reviewable, unsaved and not dismissed. Its actions are `Nhìn lại tuần`, which opens R1, and `Để sau` (accessible name "Để sau, nhìn lại tuần"), which runs `dismissWeeklyReview` and shows the toast "Bạn vẫn có thể nhìn lại trong Bản thân.", with focus on `Thêm thói quen mới`. It is not a card of the waiting tray.

**Backup reminder row.** Shown at the foot when `lastExportAt` is more than 14 days ago (or never), there are at least 10 check-ins, and `backupReminderDismissedOn !== today`. Copy: "Dữ liệu chỉ nằm trên máy này. Lần sao lưu gần nhất: {chưa có | 16 ngày trước}." with `Sao lưu ra tệp` and `Để sau`.

### T1a Entry sheet (`#/entry/:id`)

Bottom `<dialog>`, max height 90dvh, 20px top radius, Trang background, `--shadow-sheet`. Closing returns to the same scroll position. A 44px top row holds the grabber at its centre and, at its right, a 44px close button (`close` icon in Chì, named "Đóng") on every page of the sheet; the row sits outside the scrolling content, so the button stays in reach on a long sheet (2026-11-05: in the installed iPhone app a full sheet left only a thin strip of scrim to tap).

The sheet is grouped like T1b (2026-10-24). The main page holds what is decided about the entry: what to do next with it, and its rating. Three items open pages of the same sheet for its fields, and the icon beside the title opens a fourth, `#/entry/:id/{bieu-tuong|gio|ten|thu-tu}`. Each page has the label above its title as the way back (`Quay lại {label}`); that button, Esc, the scrim and the system back return to the main page, where focus goes back to the item or the icon that opened the page.

```
Main page
┌────────────────────────────────────┐
│ ───                                │
│ (💧) Uống cốc nước                 │  40px icon with a pencil, Tiêu đề
│ 06:50, hằng ngày                   │  Phụ
│ [ + Thêm thói quen sau việc này  ] │  secondary
│ Việc này giúp hay cản bạn?         │  Thân 600 (legend)
│ ┌──────┐ ┌──────────┐ ┌─────────┐  │  three radio tiles, 72px
│ │  👍  │ │    —     │ │   👎    │  │
│ │Có giúp│ │Bình thường│ │Đi ngược │  │
│ └──────┘ └──────────┘ └─────────┘  │
│ Vì sao cần ghi lại ngày?           │  text link → #/about/nhin
│ [◷] Giờ, nơi, lịch               › │
│     06:50, hằng ngày               │
│ [✎] Tên và ghi chú               › │
│     Uống cốc nước                  │
│ [⇅] Thứ tự trong ngày            › │
│     Lên, xuống                     │
│                                    │
│ Xóa việc này                     › │  --color-danger, apart
│ Có thể hoàn tác ngay sau đó        │
└────────────────────────────────────┘
```

**Main page**
- **Title:** the label (Tiêu đề 22/30), with "{time}, {schedule}" under it in Phụ ("06:50, hằng ngày"; the schedule is lowercased mid-line except a day list such as "T2, T4").
- **Icon** (2026-10-26; before, a Biểu tượng item among the others): the entry's own icon, as on the timeline, in a 40px round tile (Thẻ, 1px border) before the title, centred on the title and the line under it (both in the sheet's header: `Sheet` `titleSub`), with an 18px Mực tím pencil on its corner. It is a link to the Biểu tượng page (`Sheet` `titleAside`: drawn before the title, read after it, so focus on the title comes first), named "Đổi biểu tượng" and described by "Tự chọn: {icon name}" while it follows the label, "Tự chọn: chấm tròn" when the label names nothing, else the picked icon's name or "Chỉ chấm tròn". Its hit area is 48px. The page: one radio group, "Tự chọn theo tên" with the icon the label names now ("Đang chọn: Giường", or "Chưa khớp, đang dùng chấm tròn"), which clears `icon`; "Chỉ chấm tròn" (`'dot'`); then the nine groups, each a heading over a 6-column grid of 44px-or-larger tiles, each tile a radio named by the icon ("Giường"). The picked tile has a Mực tím ring on a 22% wash. A pick saves at once through `updateEntry` and the page stays open.
- **Next step:** secondary `+ Thêm thói quen sau việc này`. Hidden for `role: 'sleep'`. When ratings are neither finished nor deferred, it is replaced by the text button "Đánh giá từng việc trước khi thêm thói quen" → `/edit-day/rate`. The break-plan block of §13.4 T1a takes this place on a '−' entry or one with a plan.
- **"Việc này giúp hay cản bạn?"** Three tiles side by side, icon over a short name: Có giúp (thumb up), Bình thường (a dash), Đi ngược (thumb down). Each tile is a radio of one group (`rateEntry` on change), so arrow keys move the choice; the checked tile has a Mực tím outline over a faint violet wash.
- **Link** "Vì sao cần ghi lại ngày?" opens `#/about/nhin`.
- **Items** (links, as on T1b):

| Item | Status line | Page |
|---|---|---|
| Giờ, nơi, lịch | "{time}, ở {location}, {schedule}", whichever are set | Khoảng mấy giờ (`<input type="time">`, optional, with one time prompt: earlier than waking up first, whose `Đổi giờ` moves the wake time and then places the entry by time, else out of order; no bed-time prompt here; §4 O2), Kéo dài khoảng (number, in phút), Ở đâu, Diễn ra (schedule segmented control; `Chọn ngày` reveals the day chips T2 … CN), Lúc này thường vội (switch) |
| Tên và ghi chú | The label | Tên việc; Việc này tự xảy ra (switch, sets `kind: 'event'`, with the helper "Ví dụ: chuông báo thức reo, hết giờ làm."); "Vì sao việc này giúp hay cản bạn?" (the rating note) |
| Thứ tự trong ngày | "Lên, xuống" | "Đang ở giữa “{prev}” và “{next}”." (a `role="status"` line, so a move is read out), then secondary `Lên` and `Xuống` |

- Every field saves on blur through `updateEntry`.
- **Bookends** have no Thứ tự item: the wake entry stays first and sleep last. Reached by a link, the page says "Việc này luôn ở đầu ngày." or "… cuối ngày." and both buttons are disabled. They keep the sun and the moon, so the tile beside the title is only a picture, with no pencil and no link; reached by a link, the Biểu tượng page says "Việc này luôn có mặt trời mọc." or "Việc này luôn có mặt trăng." and offers nothing to pick.
- **`Xóa việc này`**, a full-width row apart at the bottom in `--color-danger`, with "Có thể hoàn tác ngay sau đó". Hidden for bookends.
  - With no dependents, it archives the entry and shows the toast "Đã xóa “{label}”" with `Hoàn tác`.
  - With dependents (`ANCHOR_HAS_DEPENDENTS`), a dialog appears: "Có {n} thói quen đang gắn sau “{label}”. Chuyển sang gắn sau việc nào?" It shows the default `suggestReanchor` as a selected row and `Chọn việc khác`, which expands the full entry list, then `Chuyển và xóa` and `Hủy`.

### T1b Habit sheet (`#/habit/:id`)

The sheet is grouped (2026-10-24: everything laid out at once read as a pile). The main page holds only today; four items and the icon beside the title each open a page of the same sheet, `#/habit/:id/{tien-do|muc|meo|bieu-tuong|chinh}`. Each page has the habit above its title as the way back (`Quay lại {habit}`); that button, Esc, the scrim and the system back all return to the main page, where focus goes back to the item or the icon that opened the page. A new page starts at the top with focus on its title (`Sheet` `page` prop).

```
Main page                                     Tiến độ
┌────────────────────────────────────┐        ┌────────────────────────────────────┐
│ ───                                │        │ ‹ Mở sách, đọc 1 trang             │
│ [📖] Mở sách, đọc 1 trang          │ Tiêu đề│ Tiến độ                            │
│ Sau khi pha cà phê, ở bàn ăn       │ Phụ    │                18                  │ 44/48 700, tím
│ ┌ Hôm nay ───────────────────────┐ │ card   │                lần                 │
│ │ Chưa làm                       │ │        │ Tuần này                           │
│ │ [          Đã làm            ] │ │        │  ●   ●   ⊗   ●   ●   ◌   ·         │ 24px marks
│ │          Hôm nay nghỉ          │ │        │  T2  T3  T4  T5  T6  Nay CN        │
│ └────────────────────────────────┘ │        │     ● đã làm  ⊗ lỡ  ☾ nghỉ          │
│ [▦] Tiến độ                      › │        │ Các tuần trước ›                   │
│     Đã làm 18 lần                  │        └────────────────────────────────────┘
│ [⌐] Cường độ                     › │
│     Khi đã quen: Đọc sách 20 phút  │
│ [◌] Mẹo cho dễ làm           (3) › │
│     Thêm mẹo giúp tăng khả năng…   │
│ [≡] Chỉnh thói quen              › │
│     Lịch, tạm dừng, thôi           │
└────────────────────────────────────┘
```

**Main page**
- The title is the current level (`capitalizeFirst`), after the habit's own icon in a 40px square tile (`--radius-md`) with a pencil, as on T1a: a link named "Đổi biểu tượng" to the Biểu tượng page, described as below. The cue sits under it in Phụ: "{Sau khi|Khi} {anchor}, ở {location}". The Dễ thấy text is not spliced in: it is a setup instruction with its own row on Mẹo cho dễ làm.
- The amber missed-twice block sits between the cue and Hôm nay when it applies.
- Hôm nay is the one card with the day's own buttons (below). The four items are links (`aria-label` = the name, the status line as `aria-describedby`), each a 64px card row with an icon:

| Item | Status line |
|---|---|
| Tiến độ | "Đã làm {n} lần", or "Chưa làm lần nào" |
| Cường độ | "Gợi ý: tăng cường độ", "Gợi ý: giảm cường độ" or "Gợi ý: gắn sau việc khác" by `stats.advice`; otherwise "Khi đã quen: {behavior}" |
| Mẹo cho dễ làm | "Thêm mẹo giúp tăng khả năng hình thành thói quen" while a tip is unused (no number: no study measured the tips together, and the studies measure different things); then "Còn {k} việc chuẩn bị" while setup tasks are open, else "Đang dùng đủ 5 mẹo". A yellow number (`--color-attention`) before the chevron counts the unused tips, read as "Còn {n} mẹo chưa áp dụng". Each time the main page shows, it bumps and sends out a fading halo three times (3.6 s, under WCAG 2.2.2's 5 s), then stays still; none under reduced motion. |
| Chỉnh thói quen | "Lịch, tạm dừng, thôi", or "Có một điều nên xem lại" while `issuesFor` finds an anchor issue |

- **Biểu tượng** (from the icon beside the title, 2026-10-26; before, an item): described as on T1a, with the habit's plain mark named as the timeline draws it: "Tự chọn: {icon name}" while it follows the text, "Tự chọn: ô vuông" when nothing matches, else the picked icon's name or "Chỉ ô vuông" (the small Mực tím square, previewed as such). The page is T1a's Biểu tượng page; "Tự chọn theo tên" reads the current two-minute text, then the full behavior when the text names nothing ("Xỏ giày" behind "Chạy bộ 20 phút" is the shoe). A pick saves through `updateHabit`.

- The sheet never says "phiếu" (2026-10-24: the word read as strange). The count is "lần".

**Hôm nay**
- `pending`: "Chưa làm" (Phụ), a full-width primary `Đã làm`, and the text button `Hôm nay nghỉ` centred under it. The latter opens chips `Ốm`, `Nghỉ có chủ đích`, `Đi xa`, `Lý do khác`, then toasts "Đã ghi: nghỉ hôm nay. Không tính là lỡ."
- `done`: "Đã làm hôm nay." plus text button `Hôm nay làm nhiều hơn`, a toggle that sets size `more`, and `Bỏ đánh dấu`.
  - **v1.2 (§14.4 T1b).** The text button `Ghi cảm giác về cường độ này` (`aria-expanded`) reveals the `FeelGroup`: "Hôm nay bạn thấy cường độ này thế nào?" (Phụ, Chì) over the three violet secondary toggles `Nhẹ quá`, `Vừa sức` and `Nặng quá` (`role="group"`, `aria-pressed`). They call `setFeel` with no label and no toast; tapping the pressed one clears it. The group opens expanded when today's check-in has `feel` or `feelAsked`.
  - The sheet's own `Đã làm` checks `feelAskDue`; when it is true it logs with `askFeel: true` and opens the group expanded. Its toast never carries choices.
- `skipped`: "Hôm nay nghỉ: {reason}." plus `Bỏ ghi nghỉ`.
- `notScheduled` and `beforeStart`: their line ("…, nhưng làm vẫn được tính.") and a full-width secondary `Đã làm`.
- `paused`: "Đang tạm dừng từ {date}." with `Tiếp tục`.
- Pending, skipped and paused states show no feel control.

**Tiến độ** (2026-10-24: the ô-li block, the counts and a five-week table with a legend sentence were too many words)
- One number: `totalReps`, every rep since the start, over "lần". It never resets after a miss. Mực tím once it is above 0.
- "Tuần này": seven 24px marks in 44px cells, Monday first, each over its weekday ("T2" … "CN"); today's reads "Nay" in Mực 700 and has a thin Mực ring around its mark.
- Under the week, always the same three marks and words: đã làm, lỡ, nghỉ (`<ul aria-label="Các dấu trên lịch">`), and a fourth, tạm dừng, only while a paused day is on the calendar (2026-11-05). No hint sentence.
- `Các tuần trước ›` (`aria-expanded`) shows the earlier weeks since the start week, at most 4, newest first, each under its range "12/10 – 18/10". A habit started this week has no toggle.

| Cell | Mark |
|---|---|
| done (`twoMinute`) | Mực tím disc with a check |
| done (`more`) | Smaller disc with a check inside a Mực tím ring |
| missed (confirmed or implicit) | Chì ring with a cross |
| unconfirmed, and today when due with nothing logged | Dashed Chì ring |
| skipped | Soft Chì disc with a moon |
| paused with nothing logged (a pause, an away stretch included; `CalendarCell.paused`) | Soft Chì disc |
| not scheduled, before start, future | Small dot |

- Cell labels follow the pattern "Thứ Ba 21/10: đã làm". The words are đã làm, làm nhiều hơn, lỡ, chưa ghi, nghỉ, tạm dừng, không có lịch, chưa tới.
- On a habit row's week dots, a paused day with nothing logged is a hollow Chì ring (2026-11-05; the dashed ring already means "chưa ghi").
- Cells within `isLoggable` are 44px buttons. A tap opens a small menu: `Đã làm`, `Nghỉ có lý do`, `Lỡ`, `Chưa ghi`.

**Cường độ**
- "Bây giờ" over the current level in a card (Thân 600), then "Khi đã quen" over `behavior`.
- `Giảm cường độ` is always visible. It opens a dialog "Nhẹ hơn nữa thì bạn sẽ làm gì?" with placeholder "Ví dụ: chỉ lấy sách ra khỏi giá", then `Lưu` and `Hủy`. Saving shows the toast "Đã giảm cường độ. Từ hôm nay, làm như vậy là đủ."
- **Upgrade** (only when `stats.advice` is `{ kind: 'upgrade' }`, which needs `upgradeEligibility.eligible` and a rhythm other than `missedTwice`): `Tăng cường độ` opens a dialog "Từ nay mỗi lần bạn sẽ làm gì?", placeholder = behavior, note "Chỉ nên tăng một chút. Lúc nào thấy nặng, bạn có thể giảm lại ngay.", then `Lưu` and `Hủy`. After saving, focus waits on the new bar.
- **Advice (v1.2, §14.4 T1b).** The advice line and buttons come from `stats.advice` (§8.5), and exactly one row applies. A feel never changes a level by itself and never makes an upgrade eligible sooner.

| `advice` | Advice line | Buttons |
|---|---|---|
| `{ upgrade, reason: 'steady' }` | "Bạn đã làm {done} trong {window} lần gần nhất, hơn 3 tuần rồi. Thấy nhẹ thì tăng một chút." | `Giảm cường độ`, `Tăng cường độ` |
| `{ upgrade, reason: 'light' }` | "Bản 2 phút nhẹ là để dễ bắt đầu. Bạn đã làm {done} trong {window} lần gần nhất, muốn thì tăng một chút." on a `start` level; otherwise "Hai lần gần đây bạn thấy nhẹ quá, và đã làm {done} trong {window} lần gần nhất. Muốn thì tăng một chút, giữ nguyên cũng tốt." | `Giảm cường độ`, `Tăng cường độ` |
| `{ shrink }` | "Lần gần nhất bạn thấy nặng quá. Bước nhỏ hơn vẫn tính là đã làm." | `Giảm cường độ` |
| `{ cue }` | "Cường độ này đã nhẹ mà vẫn có hôm lỡ. Có thể việc ngay trước chưa đủ để nhắc bạn bắt đầu." | `Giảm cường độ`, `Gắn sau việc khác` |
| `null` | none | `Giảm cường độ` |

- **Recent line.** "Gần đây bạn thấy cường độ này {counts}." (for example "nhẹ quá 2 lần, vừa sức 1 lần") shows only when `advice` is `null` and `feel.recent` is not empty, the missed-twice state included.
- **Links** under the buttons: "Vì sao lại là 2 phút?" (`#/about/hai-phut`) always, and "Vì sao hỏi điều này?" (`#/about/vua-suc`) whenever `feel.recent` is not empty.
- **Missed twice (a v1 change).** `advice` is `null` while `rhythm.state === 'missedTwice'`, so the upgrade and every advice line are hidden; the amber block on the main page is the only advice.
- `shrinkHabit` and `levelUpHabit` also clear `feel` and `feelAsked` from that habit's check-in dated today, so a rating given just before a level change never counts toward the new level. `progress.feelAskedOn` stays, so no other habit is asked that day.

**Mẹo cho dễ làm**
- A five-step bar (violet steps for tips in use) over "Đang dùng {n}/5 mẹo", then one card per tip: "Lý do của bạn" (`laws.motive`, on a faint violet wash) first, then Dễ thấy, Hấp dẫn, Dễ làm, Thỏa mãn (`satisfying.reward`, the only reward field). Each card is a `region` named by its `h3`: an icon tile (eye, heart, bolt, gift, target), the name over why it helps ("Nhìn thấy là nhớ làm", "Gắn với thứ bạn thích", "Bớt một bước, bớt ngại", "Xong là thấy vui", "Nhắc bạn vì sao mình bắt đầu"), and its state. In use: filled card, violet icon tile and check, the value in Thân 600, `Sửa`. Unused: dashed outline, yellow dot, `+ Thêm mẹo` (`Thêm mẹo {tip}`), or `+ Viết lý do` on the motive.
- **Vì sao?** (`aria-expanded`, described by the card name) opens the study behind the four levers, from `vi.about.facts`: Dễ thấy "+26%" water sold when a cafeteria put it in sight and reach (Thorndike et al. 2012); Hấp dẫn "+51%" gym visits when audiobooks were gym-only (Milkman et al. 2014, strongest in the first weeks); Dễ làm "5 lần so với 1 lần" gym visits a month at about 6 km against 8 km (Dstillery location data, a correlation); Thỏa mãn, no number (Woolley and Fishbach 2017). Each number is the study's own; none is added to another or applied to a habit it did not measure. The motive has no Vì sao.
- A card edits in place with the Flow B fields plus "Chọn nhanh": three suggestion chips per tip that fill the field, to keep or change before `Lưu`.
- One-time setup tasks sit in the card of their lever, as "Làm một lần: {task}". Ticking one strikes it through and shows "Xong! Từ giờ bắt đầu dễ hơn." right under it (a `role="status"` line), with no toast: a toast at the bottom of the sheet covered the card (2026-10-24).

**Chỉnh thói quen**: full-width rows, each named by its action with one line in Chì (its description), and `Thôi thói quen này` apart below in `--color-danger`.

| Row | Line | Does |
|---|---|---|
| `Sửa nội dung` | Tên việc, nơi làm, giờ | Goes to `/habit/:id/edit` |
| `Đổi lịch` | The schedule (`scheduleLabel`) | Dialog with the schedule control, then `Lưu` (`changeSchedule`) |
| `Gắn sau việc khác` | Đang sau: {anchor} | `/new/anchor` in re-anchor mode; leaving it returns to this page (`reanchorSheet` in the history state) |
| `Tạm dừng` (active only) | Những ngày dừng không tính là lỡ | Dialog "Tạm dừng thói quen này? Những ngày tạm dừng không tính là lỡ, các lần đã làm vẫn được giữ." with `Tạm dừng` and `Hủy`; confirming returns to the main page with focus on Hôm nay, where `Tiếp tục` is |
| `Thôi thói quen này` | Có thể hoàn tác ngay sau đó | Dialog "Thói quen này sẽ rời khỏi ngày của bạn. Các lần đã làm vẫn được tính cho người {statement}." with `Thôi thói quen này` and `Giữ lại`; confirming closes the whole sheet (unwinding to the main page's `habitBase` first) |

- Anchor issues (`issuesFor`) follow the `Gắn sau việc khác` row as Phụ lines. A paused anchor habit is named by its current level (`anchorLabel`): "“{label}” đang tạm dừng nên chưa có gì nhắc bạn bắt đầu thói quen này."
- When dependents are lifted by retiring, the toast reads "“{dep}” giờ gắn sau “{newAnchorLabel}”."

### T1c Edit habit (`#/habit/:id/edit`)

- **Title:** "Sửa thói quen".
- **Fields** and the commands they call:

| Field | Command |
|---|---|
| Người này (identity radios) | `updateHabit` |
| Phiên bản đầy đủ | `updateHabit` |
| Phiên bản 2 phút hiện tại | `editCurrentLevel`, which changes the text without creating a new level |
| Ở đâu | `updateHabit` |
| Khoảng mấy giờ | `updateHabit`, with the `Theo việc gắn vào` reset |
| The four law fields and the motive | `updateHabit` |

- Primary `Lưu`, text button `Hủy`.

### W Wizard (`#/new/:step`)

Wizard frame:
- **Full screen**, not a sheet, so it cannot be swiped away.
- **Header:** `‹ Quay lại` (history back, which is one step back), then the progress bar with `aria-label="Bước {i} trên {n}"` where n = `visibleSteps(draft).length`, then the text button `Đóng`.
  - `Đóng` navigates to `/` and keeps the draft. Toast: "Đã lưu nháp. Bạn có thể làm tiếp từ Ngày."
- **Live sentence card.** Shown from the anchor step onwards: 1px Chì 30% border, radius 8, Trang background, Câu nối size. Before then, a Phụ line shows the parts entered so far: "Tôi là người đọc sách. Mở sách, đọc 1 trang."
- **Primary button.** Pinned above the keyboard and safe area. It uses `interactive-widget=resizes-content` plus a `position: sticky; bottom: 0` footer.
- **Draft persistence.** The draft is saved to `nep:draft` on every change.
- **Focus.** On every step change, focus moves to the step's `<h1>`.
- **Interruptions.** At most one per screen; priority order is defined per step. Every interruption has a keep option.

**W-identity** (only when the active identity count ≠ 1; with exactly 1 it is preselected and skipped)
- Title "Thói quen này giúp bạn trở thành ai?", sub "Mỗi lần làm thói quen này là thêm một lần bạn là người mình muốn trở thành." (2026-11-06: "phiếu" left the counts, as on Ngày)
- **With 2 or more identities:** radios "Tôi là người {statement}", plus `Một người khác…` which reveals the prefixed input. The most recently created identity is preselected.
- **With 0 identities:** the prefixed input directly, plus the O3 chips.
- Outcome warning as in O3. Primary `Tiếp`. Missing message: "Chọn hoặc viết một người."

**W-behavior**
- Title "Một người {statement} sẽ làm gì?". With no statement: "Bạn muốn làm gì đều đặn?"
- Input placeholder "Bắt đầu bằng động từ, ví dụ: Đọc sách 20 phút". Helper "Không cần mục tiêu hay ngày kết thúc. Đây là việc bạn sẽ lặp lại."
- "Bao lâu một lần?" segmented control `Hằng ngày | Ngày làm việc | Cuối tuần | Chọn ngày`. The default is the prefilled anchor's schedule, otherwise daily.
- Outcome warning (when `looksLikeOutcome`): "Việc này nghe giống một kết quả. Thử viết hành động lặp lại được, ví dụ: “Chạy bộ 15 phút” thay vì “Giảm 5 kg”." with `Viết lại` and `Giữ nguyên`.
- Primary `Tiếp`. Missing message: "Viết việc bạn sẽ làm."

**W-tiny**
- Title "Phiên bản 2 phút là gì?", sub "Bước nhỏ nhất vẫn tính là đã làm. Đây là mức bạn ghi lại mỗi ngày."
- Suggestion chips come from `suggestTwoMinute(behavior)` (§8.6). A tap fills the input.
- Warning (when `exceedsTwoMinutes`): "Phiên bản này có vẻ dài hơn 2 phút. Thử chỉ bước đầu tiên thôi." with `Giảm cường độ` (focuses the input and selects its text) and `Giữ nguyên`.
- Footnote "“{behavior}” được giữ làm mức sau này. Bạn tự quyết khi nào nâng lên." and link "Vì sao lại là 2 phút?" opening `#/about/hai-phut`.
- Primary `Tiếp`. Missing message: "Viết phiên bản 2 phút."

**W-anchor**

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại     ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬····  Đóng │
│ Ngay sau việc nào bạn sẽ làm?                │  28/38
│ ┌──────────────────────────────────────────┐ │
│ │ Sau khi pha cà phê, tôi sẽ mở sách, đọc  │ │  live sentence
│ │ 1 trang ở bàn ăn.                        │ │
│ └──────────────────────────────────────────┘ │
│ Gắn sau: Pha cà phê, khoảng 07:00      Đổi   │  collapsed when prefilled
│                                              │
│ ─ expanded picker (no prefill or after Đổi) ─│
│ Phù hợp nhất                                 │  Mục
│ (◉) 07:00 Pha cà phê                         │  radio rows 56px
│           Ngày nào cũng có. Cùng chỗ: bàn ăn.│
│ ( ) 06:50 Đánh răng                          │
│           Ngày nào cũng có.                  │
│ Các việc khác trong ngày                     │
│ ( ) 07:15 Ăn sáng cùng gia đình              │
│           Lúc này thường vội                 │
│ ( ) 07:45 Chạy xe đi làm                     │  Chì label
│           Không có vào thứ Bảy, Chủ nhật     │
│ ( ) …                                        │
├──────────────────────────────────────────────┤
│ Ở đâu   [ bàn ăn                           ] │  pinned footer
│ Lúc     [ 07:00 ]  Theo việc gắn vào         │
│ Lúc đó bạn thường có 2 phút rảnh không?      │
│ [  Có  ] [ Thường vội ]                      │  optional
│ [                  Tiếp                    ] │
└──────────────────────────────────────────────┘
```

- **Picker contents** come from `anchorCandidates(data, draft, today)`:
  - **Phù hợp nhất:** the top 3 of `ranked`, each with its reason line.
  - **Các việc khác trong ngày:** all other `ranked` and `needsOverride` entries, in day order. `needsOverride` rows have their label in Chì plus the reason "Không có vào {days}". They stay selectable.
  - **Unavailable** rows are greyed, not selectable, and a tap shows the reason inline:
    - not consistent: "“{label}” mới làm {done} trong {window} lần gần nhất. Khi đã đều hơn (cần {needed}), bạn có thể gắn việc mới ngay sau nó."
    - not consistent, young habit (`consistency.full` false: it has had fewer scheduled times than the window, so `window` is that smaller count): "“{label}” mới có {window} lần theo lịch. Khi đã làm được {needed} lần, bạn có thể gắn việc mới ngay sau nó."
    - sleep bookend: "Sau khi đi ngủ thì không còn việc nào trong ngày."
  - Consistent habits appear as rows with the label "{twoMinute} (thói quen của bạn)".
- **Interruptions on selection,** in priority order (only the highest shows):
  1. **Vague label:** "“{label}” là một khoảng thời gian. Chính xác là ngay sau hành động nào? Ví dụ: sau khi rót cà phê, sau khi gập laptop." with `Sửa việc này` (opens the entry's label inline in the row) and `Vẫn chọn`.
  2. **Frequency gap:** "Việc này không có vào {days}. Những ngày đó thói quen mới sẽ không có tín hiệu." with `Chỉ làm {anchorScheduleLabel}` (sets the draft schedule to `intersectSchedules`), `Chọn việc khác` (clears the selection) and `Vẫn chọn`.
  3. **Chaining** (the anchor already carries habits and the stack tail passes `canAnchor`): "Sau “{anchor}” đã có “{tail}”. Gắn tiếp sau “{tail}” để thứ tự rõ ràng?" with `Gắn sau “{tail}”` and `Vẫn gắn sau “{anchor}”`.
     - When the tail is not consistent, there is no prompt. A Phụ line reads "Sẽ đứng sau “{tail}” trong ngày của bạn."
  4. **Location differs** (a Phụ line under the Ở đâu field, not a prompt): "Thói quen ở {habitLoc}, còn việc gắn vào ở {anchorLoc}. Cùng một chỗ thường dễ nhớ hơn." with `Đổi về {anchorLoc}`.
- **Ở đâu.** Required. Prefilled from the anchor's location, or from the chain root's location for a habit anchor.
- **Lúc.** Prefilled with `effectiveTime` and editable. `Theo việc gắn vào` resets `timeMin` to undefined. When the time is unknown, the field is empty and optional.
- **Spare time.** `Có` / `Thường vội`, optional. `Thường vội` sets `draft.anchorRushed` and re-ranks, and the Phù hợp nhất header changes to "Thử một trong các việc này:". The flag is written to the entry only on commit.
- **No eligible anchor.** "Chưa có việc nào diễn ra vào các ngày bạn chọn." with `Thêm một việc vào ngày của bạn`, which goes to `/edit-day` (the draft is kept).
- **Primary `Tiếp`.** Missing messages: "Chọn một việc để gắn vào." / "Viết nơi bạn sẽ làm."

**W-review**

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại     ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬  Đóng │
│ Xem lại và bắt đầu                           │
│ ┌──────────────────────────────────────────┐ │
│ │ Phiếu cho: người đọc sách                │ │
│ │ Sau khi pha cà phê, tôi sẽ mở sách, đọc  │ │  20/30
│ │ 1 trang ở bàn ăn.                        │ │
│ │ Khi đã quen: Đọc sách 20 phút            │ │
│ │ Hằng ngày, bắt đầu từ hôm nay.           │ │
│ └──────────────────────────────────────────┘ │
│ Phiên bản 2 phút đã tính là xong.            │
│                                              │
│ Làm cho dễ thành công (không bắt buộc)    ▾  │  collapsed disclosure
│                                              │
│ Bạn đang có 1 thói quen mới bắt đầu tuần     │  pacing note, Chì
│ trước. Thêm từng thói quen một thường dễ     │
│ giữ hơn.                                     │
├──────────────────────────────────────────────┤
│ [                Bắt đầu                   ] │
│ Quay lại sửa                                 │
└──────────────────────────────────────────────┘
```

- **Start line:** "{scheduleLabel}, bắt đầu từ hôm nay." When `startDateFor` returns tomorrow: "{scheduleLabel}, bắt đầu từ ngày mai, vì hôm nay đã qua giờ {lowerFirst(anchor)}."
- **Pacing note.** Shown when `oneAtATimeNudge`. When the newest habit is 7 to 13 days old: "Bạn đang có 1 thói quen mới bắt đầu tuần trước. Thêm từng thói quen một thường dễ giữ hơn." When it is under 7 days old: "Bạn đang có 1 thói quen mới bắt đầu mấy ngày trước. Thêm từng thói quen một thường dễ giữ hơn."
- **Collapsed "Làm cho dễ thành công (không bắt buộc)".** Expanded, it shows a sub line and five optional fields in this order:
  - Sub: "Điền điều nào bạn nghĩ ra ngay, còn lại để sau."
  - **Dễ thấy:** "Bạn sẽ để gì, ở đâu để nhìn thấy?", placeholder "Đặt sách lên bàn ăn từ tối hôm trước". Creates a one-time task.
  - **Hấp dẫn:** "Việc bạn thích, chỉ làm sau khi xong thói quen này", placeholder "lướt tin 5 phút". Link `Hoặc viết lại: Tôi được … vì …` switches to a reframe input, placeholder "Tôi được ngồi yên với cuốn sách vì buổi sáng là của riêng tôi".
  - **Dễ làm:** "Chuẩn bị gì trước để bắt đầu chỉ mất vài giây?", placeholder "Kẹp sẵn bút chì vào trang đang đọc". Optional select "Làm việc chuẩn bị này sau: [an entry earlier in the day]", which sets `attachToEntryId`. Without it, a one-time task is created.
  - **Thỏa mãn:** "Ngay khi xong, điều gì khiến bạn thấy dễ chịu?", placeholder "Gạch chân câu thích nhất". Fixed line: "Ghi lại chỉ cần một chạm, ngay trên dòng thói quen trong Ngày."
  - **Mong muốn:** "Điều bạn thật sự muốn khi làm việc này", placeholder "đầu óc thư thả trước giờ làm".
- **Reward conflict.** Shown once, when `rewardMayConflict(reward, statement)`: "Phần thưởng này có đi ngược với người {statement} không?" with `Đổi phần thưởng` and `Không, giữ nguyên`.
- **`Bắt đầu`:** `createHabitFromDraft`, clear the draft, navigate to `/` with `replace`, then the orchestrated insertion (§9).
- **"Mới" marker** on the row: "mới" in Nhỏ 13/18 500 Mực tím, shown while `today < startDate + 7`.

### T2 Bạn đang trở thành (`#/identities`)

Each person is a card (2026-10-24: the paragraph on "phiếu" and the ô-li field read as strange; the screen now says it with numbers, as the sheets do).

```
┌──────────────────────────────────────────────┐
│ Người bạn đang trở thành                     │  h1
│ [▦] Nhìn lại tuần                          › │  item, while a week can be reviewed
│     12/10 đến 18/10                          │
│ ┌──────────────────────────────────────────┐ │
│ │ Tôi là người đọc sách ›               18 │ │  Tiêu đề; the number 32/36 700, Mực tím
│ │                                      lần │ │
│ │ • • • ● ◉ • •  tuần này                  │ │  this week's seven dots
│ │ (✓) Chuẩn bị để tập thể dục            › │ │  filled check: done today
│ │ ( ) Mở sách, đọc 1 trang               › │ │
│ │ + Thêm thói quen cho người này           │ │  text button
│ └──────────────────────────────────────────┘ │
│ + Thêm câu “Tôi là người…”                   │
│ Đang bớt                                     │  Mục
│ [⛨] Bớt: Lướt điện thoại trên sofa         › │  item
│     Đã tránh 2 lần                           │
│ Nhìn lại                                     │  Mục
│ [↺] Kể lại ngày bình thường                › │  item
│     Lần trước: 22/10/2026                    │
│ Các lần nhìn lại trước ›                     │  disclosure
│ Đã cất ›                                     │  disclosure
└──────────────────────────────────────────────┘
```

- **Title:** "Người bạn đang trở thành", with no lead and no link about "phiếu".
- **Per active identity**, in `order`, one card (`--color-card`, `--radius-lg`, a `region` named by its statement):
  - "Tôi là người {statement}" (Tiêu đề 22/30) with a chevron, linking to `/identities/:id`: "Tôi là người" in Chì 500, the statement in Mực tím 700, as on Ngày's identity line.
  - Beside it, at the right: `total` (every done check-in of the person's habits, never reset) in 32/36 700, Mực tím once above 0, over "lần".
  - This week's seven dots (`WeekDots`, as on a habit row): a day is done when any of the person's habits was done on it, retired ones included (`identityWeek`). Read as "Tuần này đã làm {k} ngày", or "Tuần này chưa làm ngày nào"; "tuần này" follows in Chì.
  - The habits as 48px rows linking to `/habit/:id`, each named by its current level: a 20px mark first, a filled Mực tím circle with a check when it is done today (also read: "…, đã làm hôm nay"), else a hollow Chì ring; then a chevron. Paused habits show "Đang tạm dừng" and an inline `Tiếp tục`.
  - The person's live plans as items (below).
  - The text button `+ Thêm thói quen cho người này`, which calls `startDraft({ identity: { existingId } })`.
- **Text button** `+ Thêm câu “Tôi là người…”` opens an inline prefixed input, then `upsertIdentity`.
- **"Đang bớt"** (Mục): live plans with no active identity, as items (a shield icon, "Bớt: {label}", "Đã tránh {n} lần"), each opening its plan sheet.
- **"Đã cất"** is a collapsed group listing archived identities with "Tổng cộng {n} lần".
- **Empty state:** "Bạn chưa viết câu “Tôi là người…” nào." with primary `Viết câu đầu tiên`, which opens the inline input.
- **v1.2 (§14.4 Bản thân).**
  - **Top item** "Nhìn lại tuần" (a week icon), with the line "{dd/MM} đến {dd/MM}" (for example "12/10 đến 18/10"), right under the title. It shows while `canOpenReview(data, reviewWeek(today), today)` holds and no review is saved for that week, ignores `reviewDismissedWeek`, and opens R1 through `useOpenReview`.
  - **"Nhìn lại"** (SectionHeading, before "Đã cất"): the item `Kể lại ngày bình thường` (a clock turning back) with the line "Lần trước: {dd/MM/yyyy}" or "Chưa có lần nào", which starts the re-run (`useStartRerun`), then the collapsed disclosure "Các lần nhìn lại trước". It lists saved weeks with at least one note ("Tuần từ {dd/MM} đến {dd/MM}", opening R1) and runs that have a predecessor ("Kể lại ngày bình thường, {dd/MM/yyyy}", opening S3), newest first. The baseline run is never a row, and the disclosure is hidden when the list is empty.
- Items are links as on the sheets (`PageItem`): the name is the title, the line is the description.

### T2a Identity detail (`#/identities/:id`)

- Statement input with the fixed prefix, then `Lưu`.
- Collapsed "Kết quả mong muốn (không bắt buộc)".
- The habit list.
- `Cất đi`: dialog "Cất câu này đi?" with "Câu này sẽ chuyển xuống nhóm Đã cất ở cuối trang. Các lần đã làm vẫn được giữ…", `Cất đi` and `Hủy`.
  - When the identity has active habits, the copy becomes "Còn {n} thói quen cho người này. Hãy chuyển chúng sang người khác hoặc thôi chúng trước." with only `Đã hiểu`.
- Archived identities show `Lấy lại`.

### T3 Cài đặt (`#/settings`)

Groups are cards of rows (2026-10-24, the same look as the sheets): a Mục heading over a `--color-card` card, rows of at least 56px split by hairlines, each with its name (and a Chì line) at the left and its value or control at the right. Deleting everything sits apart below the groups.

```
┌──────────────────────────────────────────────┐
│ Cài đặt                                      │
│ Hiển thị                                     │
│ ┌──────────────────────────────────────────┐ │
│ │ Giao diện                     Theo máy › │ │  native <select> over the row
│ │ Tay cầm máy                       Phải › │ │
│ │ Rung khi ghi lại                  [●  ]  │ │
│ │ Âm thanh khi ghi lại              [●  ]  │ │
│ │ Cảnh chuyển động                  [●  ]  │ │
│ │ Mây, chim và sao trên nền mục Ngày.      │ │
│ └──────────────────────────────────────────┘ │
│ Ngày                                         │
│ │ Ngày mới bắt đầu lúc           [04:00]   │ │
│ │ Sửa ngày bình thường                   › │ │
│ Dữ liệu                                      │
│ │ Sao lưu ra tệp              Chưa có  (!) │ │  yellow "!" until the first backup
│ │ Khôi phục từ tệp                       › │ │
│ │ Xem thử dữ liệu mẫu                    › │ │
│ Phương pháp                                  │
│ │ Về phương pháp                         › │ │
│                                              │
│ Xóa toàn bộ dữ liệu                        › │  --color-danger
└──────────────────────────────────────────────┘
```

0. **Có bản mới** (2026-11-05), only while a downloaded version waits (`uiStore.updateReady`): a card above the groups with a `refresh` icon in Mực tím, "Có bản mới" and a small primary `Tải lại`, which runs the same reload as the update toast.
1. **Hiển thị**
   - "Giao diện": `Theo máy`, `Sáng` or `Tối`, chosen with the device's own picker (an invisible `<select>` over the row, named by the row). Writes `settings.theme` and localStorage `nep:theme` (in try/catch).
   - "Tay cầm máy": `Phải` or `Trái`, the same way, with the line "Nút ghi lại ở mục Ngày nằm về phía tay này." as its description.
   - "Rung khi ghi lại": switch, shown only when `navigator.vibrate` exists or the app is native.
   - "Âm thanh khi ghi lại": switch, on by default, shown only where the browser has Web Audio. Writes `settings.sound`; turning it on answers with one pencil stroke (§9 "Sound").
   - "Cảnh chuyển động": switch with the line "Mây, chim và sao trên nền mục Ngày." Writes `settings.skyMotion`; off, Ngày's sky stands still (T1 "The scene").
2. **Ngày**
   - "Ngày mới bắt đầu lúc": time input at the right, default 04:00, with the line "Việc làm sau nửa đêm nhưng trước giờ này vẫn tính cho hôm trước." as its description.
   - `Nhắc ghi lại`, with the reminder's time at the right (`reminderMin`), → `/settings/reminder` (T3b). Not in the demo.
   - `Sửa ngày bình thường` → `/edit-day`.
3. **Dữ liệu**
   - `Sao lưu ra tệp`, with the line "Dữ liệu chỉ nằm trên máy này" and, at the right, when the last backup was: "Chưa có", "Hôm nay" or "{n} ngày trước" (read as "Lần sao lưu gần nhất: …"). Before the first backup a yellow "!" (`--color-attention`) follows it. The tap makes the backup: the toast "Đã tạo tệp sao lưu. Tệp không có mật khẩu." and `lastExportAt` is set. In the demo the line is "Bạn đang xem dữ liệu mẫu. Tệp sao lưu tạo từ đây vẫn chứa dữ liệu thật của bạn, không có dữ liệu mẫu." and no date shows.
     - The backup file is pretty-printed JSON with no password: anyone who gets the file, in a chat or a cloud folder, can read every entry, statement and plan note. The backup toast says so in a few words, in Cài đặt and on Ngày (`vi.settings.data.backupDone`, `vi.today.exportDone` and their demo variants); encryption is not offered, because a forgotten passphrase would lose the data.
   - `Khôi phục từ tệp` → `/settings/import`.
   - `Xem thử dữ liệu mẫu`, or `Thoát dữ liệu mẫu` in the demo profile. Outside the demo, its line is "Dữ liệu thật của bạn được giữ riêng và không thay đổi khi bạn xem dữ liệu mẫu."
   - Under the card, iOS Safari non-standalone only: "Dùng Nếp từ màn hình chính" with its body and `Sao lưu ra tệp`.
   - Under the card, web non-standalone only: "Thêm vào màn hình chính" with the platform steps (the iOS steps from O1; on Android "Mở menu trình duyệt, chọn “Cài đặt ứng dụng” hoặc “Thêm vào màn hình chính”.").
4. **Phương pháp**
   - `Về phương pháp` → `/about`.
5. **`Xóa toàn bộ dữ liệu`**, a row apart in `--color-danger`, with no group heading.
   - A dialog "Xóa toàn bộ dữ liệu trên máy này?" with the body "Mọi việc, thói quen và các lần đã ghi trên máy này sẽ bị xóa. Nếp sẽ mở lại từ bước đầu tiên. Muốn giữ lại thì hãy sao lưu ra tệp trước.", and `Xóa toàn bộ` and `Hủy`. The wipe keeps no copy, and the copy promises none.
   - It resets to `emptyData`, deletes every `nep:backup:*` snapshot (`premigrate`, `preimport` and `corrupt` alike, plus any `prewipe` an older build wrote, so no snapshot outlives the wipe), removes any document an earlier localStorage-fallback launch left in localStorage (§7 storage keys), and goes to `/onboarding`.
   - Deleting from IndexedDB or localStorage is not a secure erase: the bytes can stay on disk until the browser compacts its files.
6. **Credit line** (Phụ Chì): "Ứng dụng dựa trên các ý tưởng trong sách Atomic Habits của James Clear. Nội dung được viết lại theo cách hiểu riêng, không trích nguyên văn."

### T3b Nhắc ghi lại (`#/settings/reminder`)

2026-11-05. The app has no server and sends no notification (§12): the phone's own calendar rings, from a file the user adds once. The file holds only the time, the event's name and the app's address, nothing about the habits.
- Header: back to Cài đặt. Title "Nhắc ghi lại".
- A card of two rows:
  - "Mỗi tối lúc": time input at the right. Until the user sets one it shows 30 minutes before the normal day's bed time ("Trước giờ đi ngủ 30 phút" under the label), else 21:30 (`reminderMin`). A change writes `settings.reminderMin`; a cleared field keeps the time shown.
  - `Thêm vào Lịch`, with the line "Lịch của máy nhắc mỗi ngày": builds `reminderIcs` (one VEVENT from today at that time in floating local time, `RRULE:FREQ=DAILY`, five minutes long, a display alarm at its start, the summary "Ghi lại hôm nay trong Nếp" and the note "Mở Nếp từ màn hình chính.", a UID from the document's `createdAt`, a SEQUENCE that grows with the time it was made; no link to the app, since on iPhone an https link opens Safari, whose storage is not the home-screen app's) and hands `nhac-ghi-lai-nep.ics` (`text/calendar`) to the share sheet, else downloads it. Unless the share was cancelled, it then writes the time shown into `settings.reminderMin` when none was set, sets `progress.reminderAskedOn` and shows the toast "Đã tạo tệp nhắc."
- Under the card (Phụ, Chì): "Đổi giờ thì xóa lời nhắc cũ trong Lịch rồi thêm lại." and, since the iPhone share sheet has no Lịch, "Trên iPhone: chọn Lưu vào Tệp, mở tệp trong ứng dụng Tệp rồi chọn Thêm tất cả." Not verified on a phone yet: iPhone through Tệp, and Android phones whose only calendar is Google Calendar (its phone app may not open .ics files).
- An iOS Shortcuts automation that opens the app was considered and left out: an https link opens Safari, whose storage is not the home-screen app's (README), so it would open an empty Nếp.

### T3a Khôi phục từ tệp (`#/settings/import`)

1. Title "Khôi phục từ tệp", body "Chọn tệp sao lưu .json đã tạo từ Nếp.", button `Chọn tệp` (`<input type="file" accept="application/json,.json">`).
2. The file is checked with `parseBackup` → `migrate` → `validate`:
   - Invalid JSON or shape, or a file over the import limits (§7 "Import limits"): "Nếp không đọc được tệp này. Hãy chọn tệp sao lưu có tên bắt đầu bằng “nep-sao-luu”." with `Chọn tệp khác`. A file over 100 MB gets the same message without being read. A free-text value longer than 20,000 characters is no reason to refuse: it is cut to that length (§7 "Import limits").
   - A newer schema: "Bản sao lưu này được tạo bởi phiên bản mới hơn. Hãy cập nhật ứng dụng rồi thử lại."
3. The preview shows:
   - "Bản sao lưu ngày {dd/MM/yyyy}: {e} việc trong ngày, {h} thói quen, {c} lần đã làm."
   - When current data exists: "Dữ liệu hiện tại trên máy sẽ được thay thế. Một bản sao của dữ liệu hiện tại được giữ lại trên máy."
   - Primary `Khôi phục`, text button `Hủy`.
4. On confirm:
   - Write a `preimport` backup, then `replaceAll`. When that backup cannot be written (a full store), nothing is replaced and the error step shows "Chưa khôi phục được. Hãy thử lại."; no older snapshot is deleted to make room. When the backup fits but the restored document does not, the restore is kept in memory like any failed save: the save-error banner shows and the write is retried.
   - Show the toast "Đã khôi phục dữ liệu." and go to `/`. From onboarding, also set `onboardingStep = 'done'`.

### T4 Sửa ngày bình thường (`#/edit-day`, `#/edit-day/rate`)

- `#/edit-day` reuses the O2 component with existing data and the title "Sửa ngày bình thường".
  - It shows the summary line, the `vi.onboarding.counts` sentence over every entry (bookends included, unlike the O5 jars), under the title, and a text button `Đánh giá lại` → `/edit-day/rate`.
  - Primary `Xong`.
  - It also shows inversion hints: "Có {n} việc có giờ không theo thứ tự. Chạm vào việc để sửa giờ." (when `timeInversions` is non-empty).
- `#/edit-day/rate` reuses O4. It starts at the first unrated entry, or the first entry if all are rated. Finishing returns to `/edit-day`.

### A Về phương pháp (`#/about`, `#/about/:card`)

A list of card titles as 56px rows, then one screen per card: title, body, and an optional button that opens the matching tool. All copy is final, own words:

| slug | Title | Body | Button |
|---|---|---|---|
| `nhin` | Bắt đầu bằng việc nhìn | Phần lớn những gì ta làm mỗi ngày diễn ra mà không cần nghĩ. Muốn đổi một thói quen, trước hết phải thấy nó. Ghi lại một ngày bình thường và đánh giá từng việc, không phán xét, là bước đầu tiên. | `Sửa ngày bình thường` |
| `phieu` | Mỗi lần làm là một phiếu | Bạn không trở thành một người đọc sách nhờ một lần đọc thật dài. Mỗi lần mở sách là một phiếu cho con người đó. Phiếu chỉ cộng thêm. Một ngày không làm không xóa đi phiếu nào. | `Xem Bản thân` |
| `gan` | Gắn vào việc sẵn có | Việc bạn đã làm mỗi ngày là tín hiệu tốt nhất cho việc mới. Câu “Sau khi [việc cũ], tôi sẽ [việc mới] ở [nơi]” cho thói quen một thời điểm và một chỗ cụ thể. | `Thêm thói quen mới` |
| `hai-phut` | Bắt đầu bằng 2 phút | Phiên bản nhỏ đến mức không thể từ chối giúp bạn có mặt mỗi ngày. Có mặt đều đặn quan trọng hơn làm nhiều. Khi đã quen, nâng dần lên từng chút. | none |
| `don-bay` | Bốn đòn bẩy | Một thói quen dễ giữ hơn khi tín hiệu dễ thấy, việc làm có gì đó hấp dẫn, bắt đầu thật dễ, và kết thúc bằng một cảm giác dễ chịu ngay lúc đó. Mỗi thói quen trong Nếp có chỗ cho cả bốn điều này. | none |
| `khong-lo-hai-lan` | Không lỡ hai lần | Ai cũng có ngày lỡ. Một lần lỡ là chuyện bình thường. Điều cần tránh là để lần lỡ thứ hai nối tiếp. Khi đã lỡ hai lần, thường là hệ thống cần chỉnh: thu nhỏ việc lại, hoặc đổi tín hiệu. | none |
| `cham` | Kết quả đến chậm hơn công sức | Tốt hơn 1% mỗi ngày, sau một năm bạn sẽ ở mức khoảng {compound(0.01,365)} lần so với lúc đầu. Kém đi 1% mỗi ngày, bạn còn khoảng {compound(-0.01,365)}. Ngày nào cũng gần như không thấy khác biệt, nên rất dễ bỏ cuộc trước khi kết quả kịp đến. Hãy đếm số lần làm, đừng đếm kết quả. | none |
| `bot` | Bớt một thói quen | Muốn bớt một việc, hãy làm ngược bốn đòn bẩy: giấu tín hiệu đi, nghĩ đến cái giá của nó, thêm bước cản, và để một người cùng giữ lời với bạn. Thay vì chỉ bỏ, hãy tìm việc khác đáp ứng cùng nhu cầu. | none |
| `vua-suc` (v1.2) | Vừa sức | Lúc mới bắt đầu, bản 2 phút nhẹ là đúng: việc cần nhất là có mặt. Khi đã làm đều, ta dễ giữ một việc nhất khi nó chỉ hơi quá sức mình một chút: không dễ đến mức nhàm, không khó đến mức nản. Lúc đó điều khiến người ta bỏ thường là sự nhàm chán, không phải độ khó, và những hôm chán mà vẫn có mặt là những hôm giữ thói quen lại. Thấy nhẹ quá thì nâng một chút, thấy nặng quá thì thu nhỏ lại. | none |
| `nhin-lai` (v1.2) | Nhìn lại | Khi một việc đã thành thói quen, ta làm nó mà ít để ý, kể cả lúc nó đang lệch dần. Mỗi tuần dừng lại một phút để xem mình đã làm gì, điều gì giúp, điều gì làm khó, là cách chỉnh sớm trước khi lệch xa. Câu “Tôi là người…” cũng không cần giữ chặt: khi cuộc sống của bạn đổi, câu đó có thể đổi theo. | `Nhìn lại tuần` → `#/review` |

- **Card order** (v1.2): `nhin`, `phieu`, `gan`, `hai-phut`, `vua-suc`, `don-bay`, `khong-lo-hai-lan`, `cham`, `bot`, `nhin-lai`.
- **The `nhin-lai` tool** (`CARD_TOOL['nhin-lai'] = 'review'`) shows only when `canOpenReview(data, reviewWeek(today), today)`, in the same way tools are hidden before onboarding.

- **Numbers in the `cham` card** are rendered with `formatCompound`, which gives "37,8" and "0,03".
- **Note on the `cham` copy:** "dễ bỏ cuộc" is allowed only inside `about.*`. The guilt phrase on the banned list is "đừng bỏ cuộc".
- **Contextual "Vì sao?" links** open these cards:
  - entry sheet → `nhin`
  - wizard tiny step and habit sheet → `hai-phut`
  - review levers → `don-bay`
  - amber block → `khong-lo-hai-lan`
  - Bản thân → `phieu`
  - habit sheet Mức → `vua-suc` (v1.2)
  - R1 → `nhin-lai` (v1.2)
  - S3 → `nhin` (v1.2)
- **Footer** of the list: the credit line from T3.

### Full-screen states

- **Recovery** (`status: 'recovery'`):
  - Title "Không đọc được dữ liệu đã lưu".
  - Body "Dữ liệu gốc vẫn được giữ nguyên trên máy. Bạn có thể tải về để giữ lại, rồi khôi phục từ một bản sao lưu hoặc bắt đầu lại."
  - Buttons: `Tải dữ liệu gốc`, `Khôi phục từ tệp`, and `Bắt đầu lại` (keeps the `corrupt` backup).
  - `Bắt đầu lại` asks first, in the same dialog component as the wipe, with `Bắt đầu lại` and `Hủy`. Its body says the unreadable data will no longer open in Nếp and suggests `Tải dữ liệu gốc` first; the strings are in `vi.status.recovery`. `Hủy` changes nothing, and only the confirm calls `startFresh`.
- **Read-only** (`status: 'readOnly'`): "Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục." with `Tải lại`. When the reason is that another window moved this window's localStorage data into IndexedDB (§7 storage keys), the title is "Dữ liệu đã được chuyển sang chỗ lưu chính. Tải lại để tiếp tục." instead, and the window saves nothing more.
- **Update available** (toast, never shown while the hash starts with `#/new/`, `#/onboarding`, `#/break/new/`, `#/review/` or `#/scorecard/again`): "Đã có bản cập nhật." with `Tải lại`. The service worker looks for a new version at launch and, since a home-screen app is resumed far more than launched, again when the app comes back to the screen, at most once an hour. While a downloaded version waits, Cài đặt opens with the row "Có bản mới" and `Tải lại` above its groups (§4 T3), so a toast replaced by the next one is not the only way to it.
- **ErrorBoundary:** "Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng." with `Về mục Ngày`, `Mở Cài đặt` and `Tải dữ liệu gốc`. The boundary sits inside the shell, around the routed screen, so the tab bar stays on screen and a tap on another tab clears the error. `Mở Cài đặt` reaches `Xóa toàn bộ dữ liệu` and `Khôi phục từ tệp` even when stored data makes Ngày, the installed app's start screen, throw on every launch.

---

## 5. Flows

### Flow A: first run

1. **O1.** The user taps `Kể lại một ngày của tôi`. On iOS Safari outside standalone, the add-to-home-screen block is shown first.
2. **O2.**
   - The bookends exist from the start, without a time.
   - The user answers "Mấy giờ bạn thức dậy?" with the chip 06:30, then "Mấy giờ bạn đi ngủ?" with 23:00. The keyboard opens on "Việc tiếp theo".
   - The user types "6h45 đánh răng" and presses Enter. The row "06:45 Đánh răng" appears and the caret moves to it.
   - The user taps the chip `Pha cà phê`. It is added with bếp, daily.
   - Typing "dậy và tắm" triggers the split prompt, and `Tách` creates "Dậy" and "Tắm".
   - Typing "7h30 ăn sáng" after an entry at 08:15 asks "Sớm hơn việc ở trên (08:15).", and `Chuyển lên` places it by its time.
   - After at least 3 entries, the user taps `Xong, kể hết rồi`.
3. **O3.** The user taps the chip "đọc sách", then `Tiếp`. Alternatively `Để sau`.
4. **O4.**
   - One tap per entry, with auto-advance.
   - For "Chạy xe đi làm", the user taps `Không phải ngày nào cũng có?`, then `Ngày làm việc`.
   - After the last entry, the user taps `Xem tổng kết`.
5. **O5.** The count jars fill up. The user taps a card, e.g. "Sau khi pha cà phê", which opens the wizard at `behavior` (identity auto-skipped). Alternatively `Bớt một việc đi ngược` or `Xem ngày của tôi`.

Every step writes `progress.onboardingStep` before navigating. Reopening the app mid-flow resumes on that step with all data.

### Flow B: add a habit via stacking (required path, 7 taps)

| Tap | Action |
|---|---|
| 1 | On `/`, tap the entry row "Pha cà phê". The entry sheet opens |
| 2 | `+ Thêm thói quen sau việc này`. `startDraft({ anchor: { type: 'entry', id } })`. With 1 identity, the wizard goes to `/new/behavior` ("Bước 1 trên 4") |
| — | Type "Đọc sách 20 phút". The schedule is prefilled to Hằng ngày from the anchor |
| 3 | `Tiếp` → `/new/tiny` |
| 4 | Chip "Mở sách, đọc 1 trang" |
| 5 | `Tiếp` → `/new/anchor`. The anchor is collapsed "Gắn sau: Pha cà phê, khoảng 07:00". Ở đâu is prefilled "bếp" |
| 6 | `Tiếp` → `/new/review` |
| 7 | `Bắt đầu`. The habit is created, the draft cleared, and the insertion moment plays |

Other entry points:
- **`Thêm thói quen mới` on home:** the anchor is chosen on the anchor step.
- **`Thêm thói quen cho người này`:** the identity is prefilled.
- **O5 suggestions:** the anchor is prefilled.
- **`+ Thói quen` on a day with no habit (§4 T1 empty state):** the anchor is prefilled.

Rules on the path:
- A wizard reached with an empty scorecard (only bookends) redirects to `/edit-day` with the toast "Kể lại ngày của bạn trước, để thói quen mới có chỗ gắn vào."
- **Event anchor sentence:** "Khi chuông báo thức reo, tôi sẽ mở sách, đọc 1 trang ở phòng ngủ."
- **Habit anchor sentence:** "Sau khi mở sách, đọc 1 trang, tôi sẽ viết 1 dòng vào sổ ở bàn ăn."
- **Commit side effects** of `createHabitFromDraft`:
  - creates the identity if it is new;
  - creates a task from `obvious` and, when `easy` has no `attachToEntryId`, from `easy`;
  - writes `oftenRushed` to the entry when `anchorRushed`;
  - sets `startDate`, `stackOrder` (after siblings), `levels: [{ from: startDate, text: twoMinute, reason: 'start' }]` and `schedules: [{ from: startDate, value: schedule }]`.

### Flow C: daily check-in

1. **Opening.** The app opens on `/` at the right scroll position (§4 T1).
2. **Backfill.**
   - It asks about `pendingConfirmations(data, today)`: (habit, date) pairs with status `unconfirmed`, newest first.
   - On Ngày, the backfill card of the waiting tray asks one day at a time: "Hôm qua chưa ghi", or "{Thứ Ba 20/10} chưa ghi", over the habit's current level, with the number of days left from 2 (§4 T1 "Waiting tray", 2026-10-25).
   - On R1 (§14.4), `BackfillBlock` keeps its list: the first 3 rows, "Hôm qua chưa ghi: {currentLevel}" for yesterday, otherwise "{Thứ Ba 20/10} chưa ghi: {currentLevel}", then a text button "Xem thêm {n} lần chưa ghi", which moves focus to the first row it brings in (it used to drop focus to the top of the page as it went away).
   - Buttons: `Đã làm` (`logDay done twoMinute`), `Nghỉ` (`logDay skipped reason 'other'`; 2026-10-25, the word the app uses for a rest day, was "Nghỉ có lý do"), `Không làm` (`logDay missed`). Each is one tap, and the day goes away.
   - `Để sau` sets `backfillDismissedOn = today`.
   - The word is always "chưa ghi", never "chưa làm".
3. **Check-off.**
   - A tap on the check gives haptic `tap()` and the `stroke` sound (`square` when it was the last habit still pending today; §9 "Sound"), fills the circle (120ms), draws the new tally stroke (220ms), shows the vote line for 3s, and shows the toast.
   - A bundle line flips to "Giờ bạn được: …".
   - A tap on an unscheduled or before-start habit logs a done check-in. The vote line reads "+1 phiếu cho người {statement}" the same way, and rhythm is unaffected.
   - v1.2: when `feelAskDue` holds, the toast also asks how the level felt (§4 T1 "Feel choices"). Bonus taps and backfill rows never ask.
4. **Undo.** `Hoàn tác` in the toast, or a re-tap on a done check, restores the previous state (v1.2: with the feel given on that toast).
5. **More.** `Làm nhiều hơn` in the toast, or `Hôm nay làm nhiều hơn` in the sheet, sets size `more`. It is never shown on the row.
6. **Rest.** From the habit sheet, `Hôm nay nghỉ` plus a reason.
7. **Rhythm line on the row** (from `rhythm()`):

| State | Row shows | Actions |
|---|---|---|
| `onTrack` | Nothing | |
| `unconfirmed` | Nothing extra (the backfill block handles it) | |
| `missedOnce` | Chì: "Hôm qua lỡ một lần, chuyện bình thường. Hôm nay bản 2 phút là đủ." When the miss was not yesterday: "Lần theo lịch gần nhất đã lỡ, chuyện bình thường. Hôm nay bản 2 phút là đủ." | The check control |
| `missedTwice` | Amber block (copy as in the T1 wireframe) | See below |

Amber block actions:
- **`Giảm cường độ`** (for "thói quen đang hơi khó"): the shrink dialog.
- **`Đổi việc gắn vào`** (for "tín hiệu chưa đủ rõ"): re-anchor mode.
- **`Tạm dừng`:** the pause dialog.
- **Text button `Giữ nguyên, hôm nay tôi làm`:** hides the block for today (`habit.rhythmAckOn = today`, a transient field kept in `progress.rhythmAck[habitId]`). The pending-after-miss shape stays.

### Flow D: breaking a bad habit (v1.1, see §13)

v1.1 builds this flow. §13 is its full spec and replaces the outline that stood here in v1.

1. **Start.** On the entry sheet of an entry rated '−' (not a bookend, with no live plan), the user taps the secondary button `Bớt việc này`. The About card `bot` offers the same start through `Chọn việc muốn bớt` (B0). The flow never starts from a blank form, and timeline rows carry no start control (§13.2).
2. **Plan wizard, 3 screens** (§13.4 BW). Cue and need first, then the one-time changes under Khó thấy hơn and Khó làm hơn (at least one), then the review: identity, the "Tôi không phải người …" sentence, and a folded disclosure with the reframe, the sentence to say out loud, the partner and the consequence. `Bắt đầu bớt` lands on Ngày with focus on the row's avoidance control. Shortest path: 6 taps.
3. **Avoidance tracking** (§13.4 T1 row, §13.5). The plan row's "Vừa tránh được" adds one to a separate total, "Đã tránh {n} lần". A slip is logged from the plan sheet only, and never removes a stroke.
4. **Two slips on consecutive scheduled days** open a check that says the plan needs adjusting, never the person, and offers the four levers or a replacement habit (§13.4 B1).
5. **Reviews** come on day 7, then every 28 days (§13.4 B3). **The contract card** is shared as text (§13.4 B4). **The replacement habit** goes through the habit wizard, anchored above the '−' entry and never on it (§13.4 hand-off).

---

## 6. Seed / demo data (`domain/seed.ts`)

`makeDemoData(today: DateKey, newId: () => Id): AppData` is deterministic for a given `today`. Demo lives only in `nep:data:demo`, with `progress.onboardingStep = 'done'` and `ratedAt` set.

**Identities:** "đọc sách", "giữ sức khỏe", "viết code cẩn thận".

**Weekday Scorecard** (20 entries including the bookends; rows 9, 11, 13 and 14 fill the working day hour by hour since 2026-10-24, so the sky on Ngày shows every part of the day):

| # | Time | Label | Kind | Location | Schedule | Rating |
|---|---|---|---|---|---|---|
| 1 (wake) | 06:30 | Chuông báo thức reo | event | phòng ngủ | daily | = |
| 2 | 06:32 | Lướt điện thoại trên giường | action | phòng ngủ | daily | − |
| 3 | 06:50 | Đánh răng | action | phòng tắm | daily | + |
| 4 | 07:00 | Pha cà phê | action | bàn ăn | daily | = |
| 5 | 07:15 | Ăn sáng cùng gia đình (oftenRushed) | action | bàn ăn | daily | + |
| 6 | 07:45 | Chạy xe đi làm | action | (none) | weekdays | = |
| 7 | 08:30 | Ngồi vào bàn, mở laptop | action | văn phòng | weekdays | = |
| 8 | 09:15 | Họp đầu ngày | event | văn phòng | weekdays | = |
| 9 | 10:00 | Pha trà giữa buổi | action | văn phòng | weekdays | + |
| 10 | 11:45 | Gập laptop đi ăn trưa | action | văn phòng | weekdays | = |
| 11 | 12:00 | Ăn trưa cùng đồng nghiệp | action | quán cơm | weekdays | + |
| 12 | 12:30 | Lướt mạng xã hội sau bữa trưa | action | văn phòng | weekdays | − |
| 13 | 14:00 | Họp nhóm buổi chiều | event | văn phòng | weekdays | = |
| 14 | 16:00 | Đứng dậy rót nước | action | văn phòng | weekdays | + |
| 15 | 17:45 | Hết giờ làm | event | văn phòng | weekdays | = |
| 16 | 18:30 | Về đến nhà | action | phòng khách | weekdays | = |
| 17 | 19:00 | Ăn tối | action | bàn ăn | daily | + |
| 18 | 21:00 | Xem YouTube trên sofa | action | phòng khách | daily | − |
| 19 | 22:30 | Lên giường | action | phòng ngủ | daily | + |
| 20 (sleep) | 23:30 | Đi ngủ | action | phòng ngủ | daily | − (rated "đi ngược" with note "Muốn ngủ trước 23:00") |

Totals: 7 +, 4 −, 9 =.

**Habits.** Dates are computed by walking counted days backwards from yesterday, so the states hold on any weekday or weekend.

| Habit | Identity | Anchor | Two-minute / full | Location | Schedule | Start | History | State today |
|---|---|---|---|---|---|---|---|---|
| H1 | đọc sách | entry 4 Pha cà phê | "Mở sách, đọc 1 trang" / "Đọc sách 20 phút" | bàn ăn | daily | today−40 | done on all counted days except: one `skipped` (reason `sick`) at day −12, one confirmed `missed` at day −20 followed by done (1 recovery), three `more` | onTrack, pending today |
| H2 | đọc sách → laws | — | bundle "lướt tin 5 phút", obvious "Đặt sách lên bàn ăn từ tối hôm trước" (task done), satisfying "Gạch chân câu thích nhất", motive "đầu óc thư thả trước giờ làm" | | | | | |
| H3 | viết code cẩn thận | habit H1 (chained) | "Viết 1 dòng vào sổ" / "Ghi lại 1 điều học được hôm qua" | bàn ăn | daily | today−18 | done except a confirmed `missed` on the last counted day (yesterday) | missedOnce |
| H4 | giữ sức khỏe | entry 16 Về đến nhà | "Trải thảm, giãn cơ 1 động tác" / "Giãn cơ 10 phút" | phòng khách | weekdays | today−30 | done mostly. Last 2 counted days confirmed `missed`. Past double miss 3 weeks earlier followed by done | missedTwice |
| H5 | giữ sức khỏe | entry 17 Ăn tối | "Rót cốc nước để sẵn cạnh giường" / "Uống đủ nước buổi tối" | bàn ăn | daily | today−10 | done except the last counted day, which has NO check-in | unconfirmed (backfill row) |
| H6 | viết code cẩn thận | entry 9 Pha trà giữa buổi | "Đọc lại 1 đoạn code của mình" / "Đọc lại code của mình 15 phút" | văn phòng | weekdays | today−14 | done on every counted day | onTrack |
| H7 | giữ sức khỏe | entry 13 Họp nhóm buổi chiều | "Đứng dậy đi 100 bước" / "Đi bộ 10 phút sau họp" | hành lang | weekdays | today−21 | done except a confirmed `missed` at counted day 5, followed by done | onTrack |

Row H2 is not a separate habit: it lists the Four-Laws data attached to H1. H6 and H7 keep the working day's rows from folding into "n việc khác" (Rule 5): an entry with a habit, and its neighbours, always show.

- H1 has a level history: `[{ from: start, text: 'Mở sách, đọc 1 trang', reason: 'start' }]`. It is upgrade-eligible (≥12 of last 14, ≥21 days on level).
- H4 has an `easy` prep "Để thảm tập dựng sẵn cạnh sofa" with `attachToEntryId` = entry 15, so the prep line shows under "Hết giờ làm".
- The test `seed.test.ts` asserts that the seed validates and that H1..H7 produce exactly the listed states for every weekday of `today`.

**v1.2 additions** (§14.3 "Demo seed additions"; ids drawn after every existing draw, so existing ids do not move):
- **Feel.** H1 has `'light'` at counted days 2 and 9 and `'right'` at day 16, so Mức shows the light upgrade advice on its `start` level. H3 has `'heavy'` at counted days 2 and 6 (shrink advice). H5 has `'right'` at day 9 and is asked again on its next check-off. H4 has none: it is missed twice, so it shows no advice, and it is asked on weekdays.
- **Scorecard runs.** R0, the baseline, on `today − 41`: the rows above without "Về đến nhà", plus "Xem điện thoại lúc ăn sáng" ('−') after row 5, with "Ăn tối" and "Lên giường" rated '=' (5 +, 5 −, 10 =). R1, a re-run on `today − 30`, with the current rows (7 +, 4 −, 9 =). The re-run is due.
- **Weekly review.** The week before the review week is saved with all three notes: "Để sách sẵn trên bàn ăn từ tối", "Hai tối về muộn, quên giãn cơ" and "Giãn cơ ngay khi thay quần áo". The current review week has no record.

---

## 7. Data model (`src/domain/types.ts`)

```ts
// ---------- primitives ----------
export type Id = string;                 // uuid v4 (crypto.randomUUID, getRandomValues fallback)
export type ISODateTime = string;        // Date#toISOString()
export type DateKey = string;            // 'YYYY-MM-DD', civil date of the LOGICAL local day
export type Minute = number;             // 0..1439 since local midnight
export type Weekday = 0 | 1 | 2 | 3 | 4 | 5 | 6; // 0 = Chủ nhật
export type Rating = '+' | '-' | '=';

export type Schedule =
  | { kind: 'daily' }
  | { kind: 'weekdays' }                 // T2–T6
  | { kind: 'weekends' }                 // T7, CN
  | { kind: 'custom'; days: Weekday[] }; // non-empty, unique, sorted ascending

export interface Dated<T> { from: DateKey; value: T }

// ---------- identity ----------
export interface Identity {
  id: Id;
  statement: string;          // text after "Tôi là người ", e.g. "đọc sách"
  desiredOutcome?: string;
  order: number;
  archivedAt?: ISODateTime;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- scorecard: a typical-day template ----------
export interface ScorecardEntry {
  id: Id;
  order: number;              // sparse; the only source of sequence
  role?: 'wake' | 'sleep';    // exactly one each; wake first, sleep last; undeletable
  label: string;
  kind: 'action' | 'event';
  timeMin?: Minute;
  durationMin?: number;
  location?: string;
  schedule: Schedule;
  rating: Rating | null;
  ratingNote?: string;
  oftenRushed?: boolean;
  icon?: EntryIcon;           // 2026-10-25: picked on T1a; absent = the icon the label names. Never on a bookend
  // v1.1: the reserved `breakPlanId` is removed; livePlanFor(data, entryId) derives the live plan (§13.3)
  archivedAt?: ISODateTime;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- built habit ----------
export type AnchorRef = { type: 'entry'; id: Id } | { type: 'habit'; id: Id };

export interface OneTimeTask {
  id: Id;
  text: string;
  lever: 'obvious' | 'easy';
  doneAt?: ISODateTime;
  createdAt: ISODateTime;
}

export interface FourLaws {
  motive?: string;                                      // shown as "Mong muốn"
  obvious?: { cue: string; taskId?: Id };
  attractive?: { kind: 'bundle'; wanted: string } | { kind: 'reframe'; text: string };
  easy?: { prep: string; attachToEntryId?: Id; taskId?: Id };
  satisfying?: { reward: string };
}

export interface HabitLevel {
  from: DateKey;
  text: string;                                         // the two-minute bar in force from `from`
  reason: 'start' | 'shrink' | 'upgrade';
}

export type HabitLifecycle = 'active' | 'paused' | 'retired';

export interface Habit {
  id: Id;
  identityId: Id;
  behavior: string;                 // full version
  levels: HabitLevel[];             // non-empty; ascending by from; last = current
  schedules: Dated<Schedule>[];     // non-empty; schedules[0].from === startDate
  startDate: DateKey;
  anchor: AnchorRef;
  stackOrder: number;               // among habits with the same anchor
  location: string;
  timeMin?: Minute;                 // undefined = inherit anchor end
  laws: FourLaws;
  tasks: OneTimeTask[];
  lifecycle: HabitLifecycle;
  pauses: { from: DateKey; to?: DateKey }[];  // paused on d iff from <= d < (to ?? ∞)
  icon?: EntryIcon;           // 2026-10-25: picked on T1b; absent = the icon its text, then its behavior, names
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  retiredAt?: ISODateTime;
}

// ---------- tracking ----------
export type CheckInKey = `${Id}|${DateKey}`;
export type SkipReason = 'sick' | 'rest' | 'travel' | 'other';

interface CheckInBase { habitId: Id; date: DateKey; loggedAt: ISODateTime; tzOffsetMin: number }
export type Feel = 'light' | 'right' | 'heavy';   // v1.2 (§14.3): Nhẹ quá / Vừa sức / Nặng quá
export type CheckIn =
  | (CheckInBase & { status: 'done'; size: 'twoMinute' | 'more'; feel?: Feel; feelAsked?: true })
  | (CheckInBase & { status: 'skipped'; reason: SkipReason })
  | (CheckInBase & { status: 'missed' });     // user-confirmed "Không làm"
// No check-in on a counted past day:
//   within backfill window -> 'unconfirmed' (derived); older -> implicit miss (derived).
// v1.2 feelAsked: the check-off toast (or the sheet's own Đã làm) asked about this day. It lives on the
// check-in so that undo of the check-off removes it with the check-in.

// ---------- break plan (v1.1, §13.3; why each field changed from the v1 reservation is there) ----------
export type BreakFeeling = 'tired' | 'bored' | 'stressed' | 'anxious' | 'lonely' | 'neutral';
export type BreakNeed = 'stress' | 'rest' | 'entertainment' | 'connection' | 'avoidance' | 'other';
/** The four inverted laws, in law order. Also the edit route parts and the lever buttons. */
export type BreakLever = 'hide' | 'attract' | 'block' | 'contract';
export type PlanTaskLever = 'hide' | 'block';

export interface PlanTask { id: Id; text: string; doneAt?: ISODateTime; createdAt: ISODateTime }

export interface PlanEvent {
  date: DateKey;            // logical day (settings.dayStartMin)
  at: ISODateTime;
  type: 'avoided' | 'slip';
  cueNote?: string;         // slip only
}

export interface PlanReview { on: DateKey; at?: ISODateTime; helped?: BreakLever | 'unsure'; cue?: 'present' | 'less' | 'gone' }

export interface BreakPlan {
  id: Id;
  entryId: Id;                                  // the '−' entry
  identityId?: Id;
  statement?: { kind: 'iAm' | 'iAmNot'; text: string };
  cue: { precedingEntryId?: Id; feelings: BreakFeeling[]; people?: string };
  need?: BreakNeed;
  needNote?: string;                            // kept only with need === 'other'
  invisible: PlanTask[];                        // lever 'hide' (Khó thấy hơn)
  difficult: PlanTask[];                        // lever 'block' (Khó làm hơn)
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  replacementHabitId?: Id;
  events: PlanEvent[];                          // ascending by (date, at)
  reviews: PlanReview[];                        // ascending by on
  startDate: DateKey;
  status: 'active' | 'ended';
  reviewOn?: DateKey;                           // present iff status === 'active'
  slipCheckAckOn?: DateKey;                     // the latest slip when "Để sau" or a lever was chosen on the check
  endedAt?: ISODateTime;                        // present iff status === 'ended'
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- weekly review and Scorecard runs (v1.2, §14.3) ----------
export interface WeeklyReview {
  week: DateKey;          // Monday of the reviewed week (logical days); also the record key
  at: ISODateTime;        // last saved
  helped?: string;        // "Điều gì đã giúp bạn trong tuần qua?"
  hard?: string;          // "Điều gì làm bạn thấy khó?"
  next?: string;          // "Tuần tới bạn muốn thử chỉnh gì?"
}
export interface ScorecardRunEntry {
  id: Id;                 // the ScorecardEntry id at the time
  label: string;
  rating: Rating | null;
  role?: 'wake' | 'sleep';
}
export interface ScorecardRun {
  id: Id;
  kind: 'baseline' | 'rerun';   // 'baseline' = the first run in the document
  on: DateKey;                  // logical day it was recorded
  at: ISODateTime;
  entries: ScorecardRunEntry[]; // non-archived entries in day order, bookends included; never empty
}

// ---------- settings + document ----------
export interface Settings {
  dayStartMin: Minute;                     // default 240
  theme: 'system' | 'light' | 'dark';      // default 'system'
  haptics: boolean;                        // default true
  sound: boolean;                          // default true: the pencil sounds of §9 "Sound"
  skyMotion: boolean;                      // default true: Ngày's sky moves; false stills it
  reminderMin?: Minute;                    // T3b: the evening reminder's time once set; unset shows bed time − 30 or 21:30
  handedness: 'right' | 'left';            // default 'right'
  backfillDays: number;                    // default 7
  anchorThreshold: { window: number; minDone: number };                       // 14 / 10
  upgradeThreshold: { window: number; minDone: number; minDaysOnLevel: number }; // 14 / 12 / 21
}

export type OnboardingStep = 'welcome' | 'list' | 'identity' | 'rate' | 'summary' | 'done';

export interface Progress {
  onboardingStep: OnboardingStep;
  listedAt?: ISODateTime;
  identityAt?: ISODateTime;
  ratedAt?: ISODateTime;                   // finished or deferred
  firstHabitPromptAt?: ISODateTime;
  lastExportAt?: ISODateTime;
  backfillDismissedOn?: DateKey;
  awayDeclinedOn?: DateKey;                // "Ghi từng ngày" on the away card (T1 waiting tray)
  reminderAskedOn?: DateKey;               // the reminder card on Ngày was answered (T1 waiting tray)
  backupReminderDismissedOn?: DateKey;
  rhythmAck: Record<Id, DateKey>;          // "Giữ nguyên, hôm nay tôi làm"
  reviewDismissedWeek?: DateKey;           // v1.2: "Để sau" on the Ngày offer, or R1 opened or left unsaved
  feelAskedOn?: DateKey;                   // v1.2: the logical day of the last feel ask (one ask a day)
}

export const SCHEMA_VERSION = 3 as const;   // v1.2 (§14.3); v1.1 shipped 2, v1 shipped 1

export interface AppData {
  schemaVersion: typeof SCHEMA_VERSION;
  rev: number;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  settings: Settings;
  identities: Record<Id, Identity>;
  entries: Record<Id, ScorecardEntry>;
  habits: Record<Id, Habit>;
  checkIns: Record<CheckInKey, CheckIn>;
  breakPlans: Record<Id, BreakPlan>;
  progress: Progress;
  weeklyReviews: Record<DateKey, WeeklyReview>;   // v1.2
  scorecardRuns: Record<Id, ScorecardRun>;        // v1.2
}

export interface BackupFile {
  kind: 'nep-backup';
  format: 1;
  appVersion: string;
  exportedAt: ISODateTime;
  data: AppData;
}

// ---------- wizard draft (key nep:draft; never exported) ----------
export type WizardStep = 'identity' | 'behavior' | 'tiny' | 'anchor' | 'review';
export interface HabitDraft {
  mode: 'create' | 'reanchor';
  reanchorHabitId?: Id;
  anchor?: AnchorRef;
  anchorRushed?: boolean;
  identity?: { existingId: Id } | { statement: string; desiredOutcome?: string };
  behavior?: string;
  schedule?: Schedule;
  twoMinute?: string;
  location?: string;
  timeMin?: Minute;
  laws: FourLaws;
  dismissed: string[];         // warning codes the user kept ("Giữ nguyên"); never re-shown in this draft
  breakPlanId?: Id;            // v1.1: a replacement habit started from a break plan (§13.4 hand-off)
  startedAt: ISODateTime;
}

// ---------- break plan draft (v1.1; in memory only, never persisted or exported) ----------
export type BreakStep = 'cue' | 'levers' | 'review';
export interface BreakDraft {
  entryId: Id;
  identityId?: Id;                              // undefined = "Chưa rõ, để sau" (the default)
  precedingEntryId?: Id;
  feelings: BreakFeeling[];
  people?: string;
  need?: BreakNeed;
  needNote?: string;
  hide: string[];                               // task texts, in the order chosen
  block: string[];
  statementKind: 'iAm' | 'iAmNot';              // default 'iAmNot'
  statementText?: string;
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  startedAt: ISODateTime;
}

// ---------- derived (never persisted) ----------
export type DayStatus = 'done' | 'skipped' | 'missed' | 'implicitMiss' | 'unconfirmed' | 'notCounted';
export type TodayState = 'notScheduled' | 'beforeStart' | 'paused' | 'pending' | 'done' | 'skipped';
export type RhythmState = 'onTrack' | 'unconfirmed' | 'missedOnce' | 'missedTwice';

export interface HabitStats {
  today: TodayState;
  rhythm: { state: RhythmState; pending: DateKey[]; lastMiss?: DateKey };
  totalReps: number;
  recent: { done: number; scheduled: number };
  recoveries: number;
  canAnchor: { ok: boolean; done: number; needed: number; window: number; considered: number }; // considered <= window
  upgrade: { eligible: boolean; done: number; window: number; daysOnLevel: number; considered: number };
  feel: { recent: Feel[]; signal?: 'light' | 'heavy' };   // v1.2: recent is newest first, at most 3
  advice: LevelAdvice | null;                             // v1.2: what Mức offers (§8.5)
}

// v1.2 (§14.3): Mức advice, the weekly review and the Scorecard re-run diff.
// RatingCounts is ratingCounts' { plus; minus; neutral; unrated } (§8.3); VoteStroke is { key: CheckInKey; date } (§8.6).
export type LevelAdvice =
  | { kind: 'upgrade'; reason: 'steady' | 'light'; done: number; window: number }
  | { kind: 'shrink' }
  | { kind: 'cue' };

export interface HabitWeek {
  state: 'counted' | 'noSchedule' | 'paused';
  done: number;           // scheduled done days in range (today only when done)
  considered: number;     // done + missed + implicitMiss
  unconfirmed: number;
  skipped: number;        // scheduled days in range logged as a rest day, today included
  recoveries: number;     // done days in range whose previous considered day was a miss
}
export interface WeekHabitRow {
  habit: Habit;
  week: HabitWeek;
  rhythm: HabitStats['rhythm']['state'];   // current state, not the week's
  advice: LevelAdvice | null;              // current advice
}
export interface WeekSummary {
  week: DateKey; from: DateKey; to: DateKey; includesToday: boolean;
  lastNext?: string;                        // weeklyReviews[week − 7]?.next
  pending: { habitId: Id; date: DateKey }[];// pendingConfirmations within [from, to]
  identities: { identity: Identity; total: number; added: number; strokes: VoteStroke[]; habits: WeekHabitRow[] }[];
  plans: { plan: BreakPlan; entry: ScorecardEntry; avoided: number; notes: string[]; logged: boolean; reviewDue: boolean; checkDue: boolean }[];
  rerunDue: boolean;
  lastRun?: ScorecardRun;
}

export interface RunDiffRow {
  id: Id; label: string; previousLabel?: string;
  from: Rating | null; to: Rating | null;
  plan?: 'live' | 'ended';
}
export interface RunDiff {
  first: boolean;                     // no previous run
  changed: RunDiffRow[];              // paired, rating differs; next's day order
  added: RunDiffRow[];                // from: null; next's order
  gone: RunDiffRow[];                 // to: null; prev's order
  unchanged: number;
  after: RatingCounts;                // shown only when first
  habitsAdded: { id: Id; text: string }[];
  habitsRetired: { id: Id; text: string }[];
  plansStarted: { id: Id; label: string }[];
}

export type AnchorIssue =
  | { code: 'frequencyGap'; days: Weekday[] }
  | { code: 'anchorPaused' }
  | { code: 'locationDiffers'; anchorLocation: string };

// v1.1 (§13.3, §13.5): break plan rows on the timeline
export interface TallyStroke { key: string; date: DateKey }   // VoteStroke stays and is assignable
export type PlanLine =
  | { kind: 'check' }
  | { kind: 'task'; lever: PlanTaskLever; task: PlanTask }
  | { kind: 'review' }
  | null;
export interface PlanRow {
  planId: Id;
  total: number;            // avoided events, all time
  today: number;            // avoided events today
  recent: number;           // avoided events in the last 28 days
  strokes: TallyStroke[];   // the same 28 days, chronological
  line: PlanLine;
}

export type TimelineItem =
  | { kind: 'entry'; entry: ScorecardEntry; scheduledToday: boolean; prepLines: { habitId: Id; text: string }[]; gapBeforePx: number;
      plan?: PlanRow }      // v1.1: present iff the entry has a live plan
  | { kind: 'habit'; habit: Habit; anchorLabel: string; anchorKind: 'action' | 'event' | 'habit'; chained: boolean;
      timeMin?: Minute; stats: HabitStats; isNew: boolean; bundle?: { text: string; unlocked: boolean }; issues: AnchorIssue[] }
  | { kind: 'now'; nowMin: Minute }
  | { kind: 'gap'; minutes: number }
  | { kind: 'collapsed'; entryIds: Id[] }
  | { kind: 'sleep'; minutes: number }
  | { kind: 'orphans'; habits: { habit: Habit; stats: HabitStats }[] };
```

`entry.icon` and `habit.icon` (2026-10-25) need no schema bump. The validator keeps a value it knows (`isEntryIcon`) and drops any other, or one on a bookend, without refusing the document, so a backup from a later build with more icons still loads and those rows go back to the icon their label names. An older build drops the field the same way; its next save forgets a picked icon, nothing else, which is why the bump that protects plan data (§13.3) is not worth it here.

**Storage keys** (prefix `config.STORAGE_PREFIX = 'nep:'`):

| Key | Content |
|---|---|
| `nep:profile` | `'real' \| 'demo'` |
| `nep:data:real`, `nep:data:demo` | `AppData` JSON string |
| `nep:draft` | `HabitDraft` JSON |
| `nep:backup:<premigrate\|preimport\|corrupt>:<iso>` | Raw snapshots, newest 3 kept per reason. No screen reads them back. An import writes its `preimport` copy, and the recovery screen's `Bắt đầu lại` its `corrupt` copy, before replacing anything; when that write fails (a full store, for example), the step is refused and nothing changes, and no other snapshot is deleted to make room. `Xóa toàn bộ` deletes every snapshot, so none outlives a wipe (T3 item 5) |
| `nep:backup:prewipe:<iso>` | Written only by older builds, as a copy of the whole document before a wipe. Nothing writes it or reads its content now. A launch first checks the newest such key's time against the localStorage document (the localStorage `nep:data:*` row below), then deletes every such key it finds, so a copy left by a wipe made before the update does not stay on the device |
| localStorage `nep:theme` | First-paint theme, read in `index.html` inside try/catch |
| localStorage `nep:data:*`, `nep:draft*`, `nep:backup:*` | Written only by a launch whose store fell back to localStorage (IndexedDB hung or failed). A later launch that opens IndexedDB adopts the localStorage `nep:data:real` document into IndexedDB instead of starting onboarding, then removes these localStorage keys once the document is stored there; when that first write fails, they go after the first later write of the real document that lands. It adopts when IndexedDB holds no `nep:data:real`, or only an untouched first-run document (onboarding not finished, nothing recorded), such as the one an older build stored on its first IndexedDB launch; an IndexedDB document that holds records is never replaced. An older build's `Xóa toàn bộ` left these keys in place, so the wipe wins over the rescue: whichever profile a launch opens, and before it deletes any `prewipe` key, it removes these keys when the newest `prewipe` key, in IndexedDB or localStorage, is later than the localStorage document's `updatedAt` (compared as times). A wipe older than that last edit still allows the rescue. When the `prewipe` keys cannot be listed even after retries, the launch neither adopts nor deletes them, and the next launch checks again. A tab still running on the localStorage store stops saving and asks for a reload once another tab has moved the data into IndexedDB, so its later edits are never left behind in localStorage. `Xóa toàn bộ` removes these keys too. `nep:theme` and the store marker `nep:kv` stay |

**Import limits.** `parseBackup` refuses a backup over any count or size limit below with the existing "invalid" message (T3a, and the restore on the recovery screen). Ngày (`buildTimeline`), the plan sheet (`planRecoveries`) and the vote summaries (Bản thân, the identity detail, the weekly review) run in about linear time in the size of the document, since none walks every day since a habit's start; these limits bound that size, so a crafted file cannot freeze or crash those screens on every launch. The limits sit far above anything a person creates in the UI.

| What | Limit |
|---|---|
| Habits, retired ones included | 1,000 |
| Scorecard entries | 2,000 |
| Identities | 500 |
| Break plans | 1,000 |
| Levels, schedules, pauses and tasks of one habit | 1,000 of each |
| Levels, schedules, pauses and tasks of all habits together | 50,000 |
| A free-text value (label, statement, outcome, note, plan text) | Cut to its first 20,000 characters (code points); never a reason to refuse |
| An id or record key | 20,000 characters; a longer one is refused |
| The backup file | 100 MB, checked from the file's size before it is read |

- The UI caps every free-text input at `MAX_TEXT` (20,000 characters), and every command that stores text clamps to it, so the app never creates a text an import would cut and its own backup restores unchanged. A field with a smaller cap of its own keeps it, such as the weekly review notes (200).
- After the counts and the cut, the document must load again through the launch validation (the reload check); a file whose document would not is refused.
- Only an import is checked against them. A stored document over a limit, or with a text from before `MAX_TEXT`, still loads at launch as it is, so data already on the device never lands on the recovery screen because of them; only restoring its backup cuts such a text.
- Lists that grow with use (plan events, check-ins, run entries) have no count of their own; the file-size limit bounds them, and the derivations above stay about linear in them.
- Validation refuses a record key or reference named after an `Object.prototype` member (`constructor`, `toString`, `__proto__`, `hasOwnProperty`, `valueOf` and the rest), because the app relies on `data.habits[id]` being `undefined` for an unknown id. App ids are UUIDs or fixed seed ids such as `hb-read` and `baseline`, so no real document holds one.
- Validation keeps a `rev` up to 2^52 and restarts a larger one at 2^50, and persistence counts a rev from outside the tab (an imported file, a stored value) for at most 2^50, so a document built on one keeps counting up and a reload never lowers it under another tab's copy. A rev above 2^52 can only come from a crafted file an older build imported; restarting it at 2^50, rather than pinning it at 2^52 where every save would be lowered again on the next load, lets tabs that load it adopt each other's saves. At 2^53 adding 1 no longer changes the value, so other tabs would stop adopting newer revisions and each tab's autosave would overwrite the other's edits.

**Schema version and migrations**
- `SCHEMA_VERSION = 3` since v1.2. `migrations.ts` exports `MIGRATIONS: readonly Migration[]` and `migrate(raw)`, as in the architecture. v1 shipped version 1 with no migrations; v1.1 adds `MIGRATIONS[0]` (v1 → v2), which drops `entries.*.breakPlanId` and resets `breakPlans` to `{}` (§13.3). v1.2 adds `MIGRATIONS[1]` (v2 → v3), which starts `weeklyReviews` empty and gives a document with onboarding done a baseline run (`BASELINE_RUN_ID`) of its entries as last saved (§14.3). `BackupFile.format` stays 1.
- A shipped migration is never edited.
- Every non-additive change bumps the version and adds `__fixtures__/v{N}.sample.json` (v1.1 adds `v2.sample.json`, with one active and one ended plan; v1.2 adds `v3.sample.json`, with feels, a weekly review, a baseline run and a re-run).
- When a tab of an older build saves over a newer document (a race with the migration save), nothing that build cannot see is lost. The tab that adopts the document keeps its own plans when the document is v1, and its own weekly reviews, runs, review dismissal and feels (on check-ins still done there) when it is v1 or v2. It then stores the document back one rev higher (§13.3, §14.3).
- `validation.ts` fills defaults for any missing optional field. That includes `settings.handedness`, `backfillDays`, `upgradeThreshold` and `progress.rhythmAck`, so additive fields never need a bump.
- The hydrate, save, cross-tab and export/import procedures are the architecture's §5, with the prefix and copy changes from §0.

---

## 8. Domain logic (pure; no Date.now, randomness, DOM or storage)

### 8.1 `time.ts`

The architecture functions stay unchanged: `toDateKey`, `parseDateKey`, `addDays`, `diffDays`, `weekdayOf`, `logicalToday(now, dayStartMin)`, `dayRel(min, dayStartMin)`, `minutesOf`.

Changed:
```ts
isLoggable(date: DateKey, today: DateKey, backfillDays: number): boolean
// diffDays(today, date) in [0, backfillDays]
startDateFor(anchorEndMin: Minute | undefined, nowMin: Minute, today: DateKey, dayStartMin: Minute): DateKey
// unknown or dayRel(anchorEnd) > dayRel(now) -> today; else addDays(today, 1)
```

Added 2026-10-25 (moved from `features/onboarding/chips.ts`, which re-exports them for the O2 chips):
```ts
type DayPart = 'morning' | 'work' | 'evening'; DAY_PARTS: readonly DayPart[]   // in that order
dayPartAt(min: Minute, dayStartMin: Minute): DayPart
// morning before 11:00, work 11:00 to 17:00 (inclusive), evening after; before dayStartMin -> evening
```

### 8.2 `schedule.ts`

```ts
scheduleDays(s: Schedule): ReadonlySet<Weekday>
covers(anchor: Schedule, habit: Schedule): { ok: boolean; gap: Weekday[] }   // gap = habitDays − anchorDays
intersectSchedules(a: Schedule, b: Schedule): Schedule                         // normalized: all 7 -> daily; 1–5 -> weekdays; 0,6 -> weekends; else custom
scheduleLabel(s: Schedule): string   // in copy/format.ts: "Hằng ngày" | "Ngày làm việc" | "Cuối tuần" | "T2, T4, T6"
scheduleOn(h: Habit, d: DateKey): Schedule
currentLevel(h: Habit, d: DateKey): HabitLevel
isPaused(h: Habit, d: DateKey): boolean
isScheduled(h: Habit, d: DateKey): boolean   // d >= startDate && lifecycle !== 'retired' && !isPaused && weekday ∈ scheduleOn
entryScheduledOn(e: ScorecardEntry, d: DateKey): boolean
```

### 8.3 `scorecard.ts`

- **Unchanged from the architecture:** `sortedEntries`, `orderBetween`, `rebalance`, `placeByTime`, `timeInversions`.
- `insertAfter(entries, afterId): number`: returns the order for an insert, always before the sleep bookend.
- `outOfOrder(entries, id, dayStartMin): { above: Id } | null`: the nearest timed entry above `id` whose `dayRel` is greater. It never reports the wake bookend.
- `beforeWake(entries, id, dayStartMin): { wakeId: Id; wakeMin: Minute } | null`: the wake bookend, when the timed entry `id` comes earlier in the day (by `dayRel`) than it. No order change can fix this, so the O2 prompt offers to move the wake time instead. Checked before `outOfOrder`.
- `afterSleep(entries, id, dayStartMin): { sleepId: Id; sleepMin: Minute } | null` (2026-10-25): the mirror of `beforeWake`, when the timed entry `id` comes later in the day than the sleep bookend. Null without both bookend times, and when the sleep time is not after the wake time by `dayRel` (up 14:00, to bed 05:00: a night shift has no "too late"). Checked after `beforeWake`, before `outOfOrder`.
- `ratingCounts(entries)`: `{ plus, minus, neutral, unrated }`, bookends included.
- `gapPx(deltaMin)`: `min(40, round(4 * sqrt(max(0, deltaMin))))`.

### 8.4 `text.ts`

- **Unchanged:** `normalizeVi`, `foldVi`, `isVagueAnchor`, `looksLikeOutcome`, `exceedsTwoMinutes`, `naturalPair`, `rewardMayConflict`. Their matching runs on `foldVi` output.
- `isVagueAnchor` also matches "giờ làm việc".
- `exceedsTwoMinutes` also matches `\b([2-9]|\d{2,})\s*trang\b` (more than 1 page).
- `parseTimedLine(input): { label: string; timeMin?: Minute }`:
  - It accepts a time token at the start or end of the line.
  - Recognised forms: `H`/`HH` followed by `h`, `g` or `:`, optionally followed by `mm`; `H giờ` or `H giờ mm`; and the end-of-line forms `lúc H…`.
  - `H giờ kém mm` and `Hh kém mm` (optionally `phút`) mean mm minutes before H: "6 giờ kém 15" is 05:45. A period word after it applies to H first ("1 giờ kém 15 chiều" is 12:45). "kém" without minutes gives no time. Unaccented "kem" counts only in a line typed without diacritics and only with minutes.
  - A token followed by "phút", "tiếng" or "p" is a duration and is not parsed as a time.
  - Hours 0–23, minutes 0–59. Invalid tokens are left in the label.
  - The label is trimmed and its first letter capitalized.
- `parseClock(input, role: 'wake' | 'sleep'): { timeMin: Minute; rest: string } | null` (2026-10-25) reads the answer to O2's opening questions: a time token at the start, a bare hour included ("6" is 06:00), and `rest`, the words after it. It also reads minutes after a bare hour or a spaced "h" ("6 30", "6.30", "6,30", "6h 30", "6 rưỡi" are 06:30), which `parseTimedLine` leaves in the label, and, by the accent rule, a part of the day typed without diacritics when nothing follows it ("11h dem" is 23:00; in "6h toi tat bao thuc", "toi" is "tôi"). For `sleep`, hours 7 to 11 are the evening and 12 is midnight ("11" is 23:00, "12" is 00:00) unless the token names its part of the day ("11h sáng" is 11:00). Null when no valid time leads the line ("sớm", "25h"), and when `rest` starts with a digit ("6 5"): those are more likely minutes in a form not read than a line.
- `splitCompound(label): [string, string] | null` splits on the first " và ", " rồi " or ",". A decimal comma (a digit on both sides: "1,5 lít", "7,5km") and any separator inside parentheses ("Ăn sáng (bánh mì, sữa)") do not count. Both parts must be at least 2 characters, and the second part is capitalized.
- `lowerFirst(s)` lowercases the first letter unless the text starts with a name: a first word with another capital ("YouTube", "TV") or a name from the small `LEADING_NAMES` list typed with its capital ("Netflix", "YouTube", "TikTok", "Facebook", "Zalo", "Google", "Hà Nội"). The list matches whatever the case after that first capital, so "Youtube …" and "Tiktok …" keep their capital as well. `copy/sentences.ts` keeps an identical copy.
- `samePlace(a, b)` compares two locations after `normalizeVi`, dropping trailing punctuation and a leading "ở"/"tại" the user typed, so "ở nhà" and "nhà" are one place (the `sameLocation` score and the `locationDiffers` issue use it). Copy splices a location after "ở" through `placePhrase` (copy/sentences.ts), which drops the same prefix, so no sentence reads "ở ở nhà".
- `suggestTwoMinute(behavior): string[]` (max 2): the first matching verb, after `foldVi`, wins.

| Verb | Suggestion |
|---|---|
| đọc | Mở sách, đọc 1 trang |
| chạy | Mang giày chạy, ra tới cửa |
| viết | Viết 1 câu |
| code / lập trình | Mở editor, viết 1 dòng |
| học tiếng anh | Mở app, học 1 từ |
| học | Mở tài liệu ra |
| thiền | Ngồi yên, hít thở 3 lần |
| tập / giãn cơ | Trải thảm, làm 1 động tác |
| dọn | Dọn 1 món đồ |
| uống nước | Rót 1 cốc nước |
| (fallback) | Chuẩn bị để {lowerFirst(behavior with digits+units stripped)} |

### 8.5 `rhythm.ts`

```ts
dayStatus(h: Habit, checkIns, d: DateKey, today: DateKey, backfillDays: number): DayStatus
// notCounted if !isScheduled(h,d) or d >= today (today is never a miss)
// check-in done -> 'done'; skipped -> 'skipped' (not counted in walks); missed -> 'missed'
// no check-in: diffDays(today,d) <= backfillDays -> 'unconfirmed' else 'implicitMiss'

todayState(h, checkIns, today): TodayState
// retired never rendered; paused -> 'paused'; check-in today done/skipped -> that;
// today < startDate -> 'beforeStart'; !isScheduled -> 'notScheduled'; else 'pending'
// The check-in is read before the start date so a bonus tap on a before-start habit shows as done and a
// re-tap undoes it (Flow C 3–4). Rhythm numbers ignore that rep: isScheduled is false before startDate.

rhythm(h, checkIns, today, backfillDays): HabitStats['rhythm']
```

`rhythm` rules:
1. If today is `done`, the result is `onTrack`.
2. Walk d = yesterday, yesterday−1, … down to `startDate`, with a hard cap of 3660 iterations. Skip `notCounted` and `skipped`. Collect each status until the first `done`, or until 2 non-done statuses are collected.
3. When nothing was collected, the result is `onTrack`.
4. When any collected status is `unconfirmed`, the result is `unconfirmed`, with `pending` = those dates.
5. One `missed` or `implicitMiss` gives `missedOnce`; two give `missedTwice`. `lastMiss` is the most recent one.

The remaining `rhythm.ts` functions:
```ts
recent(h, checkIns, today, backfillDays, n = 30): { done; scheduled }
// last n days with status in {done, missed, implicitMiss} up to yesterday, plus today if done.
// Unconfirmed, skipped and notCounted days are excluded from both numbers.

recoveries(h, checkIns, today, backfillDays): number
// over days startDate..today with status in {done, missed, implicitMiss} (today only if done), count
// each 'done' whose previous such day is missed or implicitMiss. That walk defines the count, not
// the cost: the count is worked out from the habit's done check-ins rather than by visiting every
// day since startDate, so Ngày stays about linear in the document (§7 "Import limits").

totalReps(habitId, checkIns): number      // all done check-ins, any day (bonus days included)

canAnchor(h, checkIns, today, {window, minDone}, backfillDays)
// last `window` days with status in {done, missed, implicitMiss} (up to yesterday, plus today if done);
// ok = done >= minDone && lifecycle === 'active'; considered = how many such days there were (< window
// while the habit is young)

upgradeEligibility(h, checkIns, today, {window, minDone, minDaysOnLevel}, backfillDays)
// level = currentLevel(h, today); daysOnLevel = diffDays(today, level.from)
// considered days = as in canAnchor, restricted to days >= level.from
// eligible = daysOnLevel >= minDaysOnLevel && considered.length >= window && done >= minDone && lifecycle === 'active'
// v1.2: also returns considered = considered.length (feel.ts reads it for the cue advice)

calendarCells(h, checkIns, today, backfillDays, weeks = 5): { date; status: DayStatus; size?: 'twoMinute' | 'more'; isToday: boolean; loggable: boolean; paused: boolean }[]
// Monday-first grid ending with the week containing today

pendingConfirmations(data, today): { habitId; date }[]
// every active, non-paused habit; dates in [today-backfillDays, yesterday] with status 'unconfirmed'; newest first

habitStats(data, h, today): HabitStats      // composes the above
// v1.2: feel = { recent: recentFeels(h, checkIns, today), signal: feelSignal(recent) } and
//       advice = levelAdvice(h, { rhythm, upgrade, feel }, settings.upgradeThreshold) (domain/feel.ts)
```

**v1.2 feel and advice** (`domain/feel.ts`, §14.6). A feel rating is advice, never automation: it changes which Mức line and button show, never a level, and never makes an upgrade eligible sooner.
- `recentFeels` lists the feels of done check-ins dated in `[max(currentLevel(h, today).from, today − 27), today]`, newest first, at most 3. A level change starts a new list.
- `feelSignal` is `'heavy'` when the newest feel is heavy, and `'light'` when the two newest exist and are both light.
- `levelAdvice`, the first rule that applies: not active or `missedTwice` → `null` (the amber block is the only advice); heavy → `{ shrink }`; upgrade-eligible → `{ upgrade }` with reason `'light'` under a light signal, else `'steady'`; light with a full window (`considered >= window`) and `done < minDone` → `{ cue }`; otherwise `null`.
- `feelAskDue(data, h, today)` decides whether a check-off asks (§4 T1 toast).

### 8.6 `votes.ts`

```ts
votes(data, identityId): number
// cumulative: done check-ins whose habit.identityId === identityId (retired habits and archived identities included).
// Never decreases on a miss. The headline number everywhere.

pace(data, identityId, today, days: 7 | 30): number
// done check-ins with date in (today − days, today]; UI label "Nhịp gần đây", never "phiếu"

voteStrokes(data, filter: { identityId } | { habitId }, today, windowDays?: number): { key: CheckInKey; date: DateKey }[]
// chronological by (date, loggedAt); windowDays limits to (today − windowDays, today]

tallyLayout(count: number, widthPx: number, size: 'strip' | 'block' | 'field'):
  { side: number; pitch: number; groupsPerRow: number; rows: number; visible: number; hidden: number }
// side/pitch: strip 16/24, block 16/24, field 24/32; groupsPerRow = floor(widthPx / pitch)
// maxRows: strip 1, block 3, field 8; capacity = groupsPerRow * 5 * maxRows
// visible = min(count, capacity); hidden = count − visible (the newest strokes are shown)

strokeJitter(seed: string): { angleDeg: number; lengthScale: number }
// FNV-1a 32-bit hash of seed -> angle in [−4, 4], scale in [0.92, 1.08]; deterministic

identitySummaries(data, today): { identity; habits: Habit[]; total; p7; p30 }[]
```

Tally rendering (`ui/Tally.tsx`) per surface:

| Surface | Window | Layout | Label next to the strokes |
|---|---|---|---|
| Timeline strip | `voteStrokes({habitId}, today, 28)` | `strip` | "{totalReps} phiếu" (Nhỏ 13/18 500, Mực tím) |
| Habit sheet block | 84 days | `block` | Total printed below |
| Bản thân field | All-time | `field` | When `hidden > 0`: "Cùng {hidden} phiếu trước đó" |

The tally SVG carries `role="img"` and a label:
- strip and block: `aria-label="{totalReps} phiếu cho người {statement}, {windowCount} phiếu trong 4 tuần gần đây"`; when the habit's identity is missing (a damaged import), "{totalReps} phiếu, {windowCount} phiếu trong 4 tuần gần đây" (`habit.tally.labelNoIdentity`), on the Ngày row as on the habit sheet;
- field: `aria-label="{total} phiếu cho người {statement}"`.

### 8.7 `anchors.ts`

```ts
anchorEnd(data, ref: AnchorRef): Minute | undefined
// entry: timeMin + (durationMin ?? 0); habit: effectiveTime(habit) + 2; undefined if unknown anywhere

effectiveTime(data, h: Habit): Minute | undefined     // h.timeMin ?? anchorEnd(h.anchor)

anchorCandidates(data, draft, today): { ranked: Candidate[]; needsOverride: Candidate[]; unavailable: Candidate[] }
```

`anchorCandidates` rules:
- **Pool:** active entries except `role: 'sleep'`, plus active habits other than the one being re-anchored and other than any habit for which `wouldCycle` is true.
- **Unavailable:** habits failing `canAnchor` (with reason `notConsistent`), the sleep bookend (`sleep`), and, since v1.1, entries with a live break plan (`breakPlan`, score 0). The wizard's tap reason for the last is "Bạn đang bớt “{label}”, nên việc mới không gắn sau nó." (§13.6).
- **Consistency.** Every habit candidate carries `consistency: { done; needed; window; full }` from `canAnchor`: `window = min(threshold.window, considered)`, so a young habit is never described against days it has not had; `full = considered >= threshold.window`.
- **needsOverride:** candidates whose `covers(anchorSchedule, draft.schedule ?? daily).ok` is false, with reason `frequencyGap`. An entry's schedule is its own; a habit's is its current schedule.
- **Score:**

| Condition | Points |
|---|---|
| anchor covers all 7 days (`daily`) | +3 |
| location equals `draft.location` (`samePlace`) | +2 |
| `naturalPair(label, behavior)` | +1 |
| kind event | +1 |
| `oftenRushed`, or this anchor marked rushed in the draft | −3 |
| rating '−' | −2 |
| `isVagueAnchor` | −5 |

- **Order:** sorted by score descending, then by day order.
- **Reason copy** (joined with ", ", sentence-capitalized, ending with "."): daily → "ngày nào cũng có"; sameLocation → "cùng chỗ: {location}"; event → "tự xảy ra, không cần nhớ"; oftenRushed → "lúc này thường vội"; rating '+' → "đã là việc có giúp bạn".

```ts
rankFirstHabitAnchors(data, today, n = 3): Candidate[]
// entries only; excludes sleep, rating '−', vague, and (v1.1) entries with a live plan, whatever their rating;
// requires daily, falling back to weekdays when fewer than n; same score without location/pair terms

spreadFirstHabitAnchors(data, n = 3): { top: Candidate[]; rest: Candidate[] }   // 2026-10-25, O5 and Ngày's "+ Thói quen"
// the same pool and scores as rankFirstHabitAnchors, spread over the day: each entry's part is
// dayPartAt(its time, else the nearest time above it in the day, from any entry, else morning);
// the best entry of each part (morning, work, evening), the best of the rest when a part has none;
// top = min(n, pool) entries, rest = the other pool entries, both in day order.
// Best = higher score, then rated '+', then a time of its own, then not the wake bookend (every day
// has one; a line the user told says more), then earlier in the day.

wouldCycle(data, habitId, anchor): boolean          // walk anchor chain upward; true if habitId is reached
stackTail(data, ref: AnchorRef): Habit | undefined  // last habit in depth-first order of the chain under ref
stackChain(data, habitId): [ScorecardEntry, ...Habit[]]
suggestReanchor(data, entryId): AnchorRef           // previous active entry in order without a live plan (v1.1);
                                                    // the wake entry if none
assertAnchorTarget(data, anchor): void              // v1.1: an entry with a live plan throws
                                                    // ANCHOR_NOT_ELIGIBLE { reason: 'breakPlan' }
issuesFor(data, h, today): AnchorIssue[]            // frequencyGap / anchorPaused / locationDiffers
```

**Structural invariant.** A habit's position is derived only from `anchor` and `stackOrder`. Commands guarantee:
- `moveEntry` and `updateEntry` carry the stack along automatically, since position is derived.
- `archiveEntry` with dependents requires `reanchorTo`. Dependents are appended after the target's existing children, keeping their relative `stackOrder`.
- `archiveEntry` also moves every prep line attached to the entry (`laws.easy.attachToEntryId` of non-retired habits): to `reanchorTo` when it is an entry, else to `suggestReanchor`, whichever first is still earlier in the day than the habit's root entry. With neither, the prep becomes a one-time task. No habit is left pointing at an archived entry.
- `retireHabit` lifts its direct children to its own anchor, after its siblings.
- `reanchorHabit` rejects cycles (`ANCHOR_CYCLE`) and ineligible habit anchors (`ANCHOR_NOT_ELIGIBLE`).
- **v1.1, break plans** (§13.6 "Interaction with anchors"). `assertAnchorTarget` guards `createHabitFromDraft`, `reanchorHabit`, `archiveEntry`'s `reanchorTo` and `moveChildren`, so no habit is newly placed after an entry with a live plan. Habits already anchored to the entry when a plan starts stay where they are. After the plan ends, the dependents block offers `moveChildren` to the entry above (`anchorAbove`). `ReanchorDialog` leaves out entries with a live plan.

### 8.8 `timeline.ts`: agenda ordering

```ts
buildTimeline(data, today, nowMin, opts: { expandedRuns: ReadonlySet<string> }): TimelineItem[]
```

1. **Entries.** `E` = active entries sorted by `order`. For each entry, emit the `entry` item, then its habit chain: habits with `anchor = entry`, lifecycle not retired, sorted by `(stackOrder, createdAt)`. After each habit, recursively emit the habits anchored to it, depth-first. Chained habits get `chained: true`.
2. **Gaps.** For consecutive entries A and B that both have a known `timeMin`: Δ = dayRel(B) − dayRel(A), and 0 when negative.
   - Δ > 120: emit `{ kind: 'gap', minutes: Δ }` before B, with `B.gapBeforePx = 0`.
   - Otherwise `B.gapBeforePx = gapPx(Δ)`.
   - Entries with an unknown time get 0.
3. **Interpolation.** For entries without a time, positions are interpolated linearly by index between the nearest known neighbours. This is used for the now comparison only and is never displayed.
4. **Now marker.** Inserted once, before the first entry whose (known or interpolated) `dayRel` is greater than `dayRel(nowMin)`. It is emitted only when a known time ≤ now exists earlier and a known time > now exists later.
5. **Collapsed runs.** A run is a maximal sequence of at least 4 consecutive entries such that each entry:
   - anchors no habit;
   - is not directly before or after an entry that anchors a habit;
   - is not adjacent to the now marker;
   - has no prep line;
   - is not a bookend.

   It becomes `{ kind: 'collapsed', entryIds }` unless the run key (first id) is in `expandedRuns`.

   Nothing folds until a habit that is not retired has `startDate < today` (2026-10-25). Before the first habit is past its first day, the whole day the user described shows, and it does not shrink the moment that habit appears. A habit added after its anchor has passed starts tomorrow (`startDateFor`), so the day folds from the day after that.
6. **Sleep band.** Last, when both bookends have times: `minutes = (wake − sleep + 1440) % 1440`.
7. **Orphans.** Habits whose anchor cannot be resolved, or that the visited set skips, go into a final `orphans` item.
8. **Bundle.** `bundle = laws.attractive?.kind === 'bundle' ? { text: wanted, unlocked: today === 'done' } : undefined`.
9. **`isNew`.** `diffDays(today, startDate) < 7`.
10. **Prep lines.** `prepLines` of an entry lists `laws.easy.prep` of the active habits whose `attachToEntryId` is that entry and that are due today (`isScheduled(h, today)`: on schedule, not before `startDate`, not paused).

```ts
nextUp(items): Id | undefined
// first habit item with stats.today === 'pending' after the now marker; else the first pending habit anywhere
```

### 8.9 `draft.ts`

```ts
visibleSteps(draft, data): WizardStep[]
// 'identity' omitted when the active identity count === 1 and draft.identity is set to it

validateStep(step, draft, data): { ok: boolean; missing?: CopyKey; warning?: WarningCode }
// warning = highest-priority warning not in draft.dismissed

canCommit(draft): boolean      // identity, behavior, twoMinute, anchor, location, schedule
draftToHabit(draft, data, ctx): { habit: Habit; newIdentity?: Identity; entryPatch?: Partial<ScorecardEntry> }
// a prep whose attachToEntryId no longer names an active entry (deleted while the draft was saved)
// becomes a one-time task (dropStalePrep), never an error
dropStalePrep(data, laws): FourLaws  // laws without an easy.attachToEntryId that is not an active entry
oneAtATimeNudge(data, today): { show: boolean; daysAgo: number }   // newest active habit with diffDays < 14
```

### 8.10 `accumulation.ts`: 1% display

- `compound(rate: number, days: number): number` = `(1 + rate) ** days`.
- `formatCompound(x)` in `copy/format.ts`: one decimal when x ≥ 1, two decimals otherwise, with a Vietnamese decimal comma.
- The result appears only in the `cham` About card. It is never applied to user data.

### 8.11 `commands.ts`

All are `(data, input, ctx) => AppData`:

| Command | Input | Notes |
|---|---|---|
| `addEntry` | `{ label; kind?; timeMin?; location?; schedule?; afterId? }` | |
| `updateEntry` | `{ id; patch }` | 2026-10-25: `patch.icon` sets an `EntryIcon` (an activity icon or `'dot'`) and `undefined` clears it, so the row follows its label again. `INVALID_INPUT` for an unknown value or on a bookend |
| `moveEntry` | `{ id; dir }` | No-op for bookends. Never moves across the bookends |
| `rateEntry` | `{ id; rating; note? }` | |
| `archiveEntry` | `{ id; reanchorTo? }` | Moves attached prep lines (§8.7). v1.1: also ends the entry's live break plan in the same command, so one undo restores both |
| `finishListing`, `finishRating` | `{}` | |
| `setOnboardingStep` | `{ step }` | |
| `completeOnboarding` | `{}` | `onboardingStep = 'done'`. v1.2: also records the baseline Scorecard run (`kind: 'baseline'`, `on = today`, `id = ctx.newId()`) when no run exists and a non-bookend entry exists |
| `upsertIdentity` | `{ id?; statement; desiredOutcome? }` | |
| `archiveIdentity`, `restoreIdentity` | `{ id }` | Archive throws `INVALID_INPUT` while active habits exist |
| `createHabitFromDraft` | `{ draft }` | v1.1: when `draft.breakPlanId` names a live plan, sets its `replacementHabitId` to the new habit, and acks the plan's two-slips check when it is due. A missing or ended plan is ignored |
| `updateHabit` | `{ id; patch }` | 2026-10-25: `patch.icon` sets an `EntryIcon`, `undefined` clears it; an unknown value is `INVALID_INPUT`. An unknown new `attachToEntryId` is `INVALID_INPUT`. An archived one (laws read before the delete) keeps the stored live prep entry, else the prep becomes a one-time task |
| `editCurrentLevel` | `{ id; text }` | |
| `logDay` | `{ habitId; date; status; size?; reason?; askFeel? }` | Throws `DATE_NOT_LOGGABLE` outside `isLoggable`. v1.2: `status 'done'` with `askFeel` writes `feelAsked: true` and sets `progress.feelAskedOn = ctx.today`; done over an existing done keeps `feel` and `feelAsked`; every other replacement drops both |
| `clearDay` | `{ habitId; date }` | |
| `setSize` | `{ habitId; date; size }` | v1.2: keeps `feel` and `feelAsked` |
| `shrinkHabit`, `levelUpHabit` | `{ id; text }` | Appends a `HabitLevel` from today. Same-day repeat replaces the last level. v1.2: also removes `feel` and `feelAsked` from that habit's check-in dated today, in the same command, so one undo restores everything. `progress.feelAskedOn` stays |
| `changeSchedule` | `{ id; schedule }` | Appends `Dated` from today, replacing a same-day entry |
| `reanchorHabit` | `{ id; anchor }` | |
| `pauseHabit`, `resumeHabit`, `retireHabit` | `{ id }` | |
| `addTask`, `completeTask`, `uncompleteTask` | | |
| `ackRhythm` | `{ habitId }` | |
| `dismissBackfill`, `dismissBackupReminder` | `{}` | |
| `markExported` | `{}` | |
| `updateSettings` | `Partial<Settings>` | |
| `moveChildren` (v1.1) | `{ entryId; to: AnchorRef }` | Moves the entry's direct non-retired children under `to` via `appendUnder`, after `assertAnchorTarget`, keeping their order. A no-op when there are none. `NOT_FOUND`, `ANCHOR_NOT_ELIGIBLE` |

**v1.2 reflection commands** (§14.6). `domain/reflectCommands.ts` holds them, and `commands.ts` re-exports them. None takes an `undoLabel` and none bumps the rev; a no-op returns `data`.

| Command | Input | Notes |
|---|---|---|
| `setFeel` | `{ habitId; date; feel: Feel \| null }` | The date must be loggable and its check-in done. `null` clears `feel` and keeps `feelAsked`. `NOT_FOUND`, `DATE_NOT_LOGGABLE`, `INVALID_INPUT {reason: 'notDone' \| 'feel'}`. From the toast it is applied with `extendUndo` (§14.6 Undo) |
| `recordWeeklyReview` | `{ week; helped?; hard?; next? }` | Upserts `{ week, at: ctx.now, … }`. `undefined` keeps a field, empty text clears it, text is trimmed and capped at 200 characters. `INVALID_INPUT {reason: 'week'}` for a non-Monday or future week; `{reason: 'notReviewable'}` for a new record outside the reviewable review week of today, or of yesterday (the Sunday grace, §14.6) |
| `dismissWeeklyReview` | `{ week }` | `progress.reviewDismissedWeek = week`. `INVALID_INPUT {reason: 'week'}` for a non-Monday |
| `recordScorecardRun` | `{}` | Snapshots the non-archived entries in day order. `'baseline'` when no run exists, else `'rerun'`. A `rerun` on the same day is replaced in place and keeps its id. `INVALID_INPUT {reason: 'empty'}` with no non-bookend entry |

**Undo (v1.2).** `appStore.apply(cmd, input, { undoLabel })` takes the one undo snapshot behind a toast's `Hoàn tác`, and an unlabelled apply drops it. `apply(cmd, input, { extendUndo: label })` keeps the current snapshot and label untouched only when `undo?.label === label`, and otherwise behaves as an unlabelled apply. The feel toast passes the check-off's label, so `Hoàn tác` restores the state before the check-off. `apply(cmd, input, { keepOnUndo: true })` is for a change that stands on its own, whatever the snapshot undoes (R1's `dismissWeeklyReview`, §14.2). The command also runs on the current snapshot, which keeps its label, so a later `Hoàn tác` restores everything but that change. Without a snapshot it is a plain unlabelled apply. `undoLabel` wins when both are given.

**v1.1 plan commands.** `domain/breakCommands.ts` holds `createBreakPlan`, `updateBreakPlan`, `addPlanTask`, `completePlanTask`, `uncompletePlanTask`, `removePlanTask`, `logAvoided`, `unlogAvoided`, `logSlip`, `clearSlip`, `ackSlipCheck`, `recordPlanReview`, `snoozePlanReview` and `endBreakPlan`. `commands.ts` re-exports them and exports `appendUnder` for them. Their inputs, rules, errors (`PLAN_NOT_ELIGIBLE`, `PLAN_INCOMPLETE`, `PLAN_NOT_ACTIVE`) and undo labels are in §13.6.

### 8.12 Unit tests to write (Vitest, `domain` project, both TZ runs)

| File | Tests |
|---|---|
| `time.test.ts` | `toDateKey` at 06:59 in UTC+7 does not return yesterday; `logicalToday` at 00:40, 03:59 and 04:00 with dayStart 240; `addDays` across 2026-03-08, 2026-11-01, month and year ends, and 2028-02-29; `isLoggable` at the window edges (0, 7, 8); `startDateFor` before, at and after the anchor end, and across midnight |
| `schedule.test.ts` | `covers` gap lists; `intersectSchedules` normalisation; `scheduleOn` and `currentLevel` with mid-history changes; pause boundaries (`to` exclusive) |
| `text.test.ts` | every detector with diacritics, folded and NFD input; `parseTimedLine` on "6h45 đánh răng", "đánh răng 6:45", "18g ăn tối", "7 giờ 15 họp", "đọc sách 20 phút" (no time), "25h chạy" (invalid kept); `parseClock` on "6h20", "6", "23h15", "6h20 thức dậy" (rest), "6h35 tắt báo thức", "11" and "12" for bed time (23:00, 00:00), "11h sáng" (11:00), "6 30", "6.30", "6h 30" and "6 rưỡi" (06:30), "6h sang" and "11h dem" (read) against "6h toi tat bao thuc" (kept in rest), "sớm", "25h" and "6 5" (null); `splitCompound`; `suggestTwoMinute` table and fallback |
| `activityIcon.test.ts` | every icon has keywords, lowercase with diacritics, each on one icon only; `autoIcon` on the sample day and the O2 chips; longest keyword, then the earlier; whole words with their own diacritics ("Kiểm tra" is not "trà", "Bánh mì" is not noodles, "Uống cafein" is not coffee); labels typed without diacritics, where a one-word keyword with diacritics never matches ("di ve" is not "vẽ"); keywords unique as matched, with and without diacritics; nothing for an unknown label; `shownIcon` order |
| `scorecard.test.ts` | midpoint insert; rebalance; inserts never pass the sleep bookend; 00:30 placed after 23:00 with dayStart 04:00; `outOfOrder`; `beforeWake`; `afterSleep` (23:30 and 00:30 against 23:00 reported; 22:30, exactly 23:00, untimed, bookends, unknown ids and an untimed bookend not; up 14:00 to bed 05:00 never); `ratingCounts`; `gapPx(0)=0`, `gapPx(25)=20`, `gapPx(200)=40` |
| `rhythm.test.ts` | onTrack; done today repairs; yesterday unlogged gives `unconfirmed` (pending = [yesterday]); confirmed missed gives `missedOnce`; two confirmed gives `missedTwice`; one confirmed plus one unconfirmed gives `unconfirmed`; unlogged older than 7 days gives implicit `missedTwice`; skipped days transparent; pause transparent; before start; weekday habit on Monday with Thu+Fri missed gives `missedTwice`; a schedule change judged per day; bonus rep on an unscheduled day counts in `totalReps` but not `recent`; `recoveries` counts done-after-miss and is unaffected by unconfirmed; `canAnchor` 10/14; `upgradeEligibility` false at 12/14 with 20 days on level, true at 21, and reset by `shrinkHabit` |
| `votes.test.ts` | `votes` never decreases when a miss is added; retired habits and archived identities keep votes; `pace` window edges; `tallyLayout` for strip at width 218 (9 groups, capacity 45) and field hidden counts; `strokeJitter` determinism and range |
| `anchors.test.ts` | scoring and order; frequency override bucket; vague penalty; unavailable habit reasons; sleep excluded; `wouldCycle`; `stackTail` depth-first; `suggestReanchor`; `effectiveTime` chain and an unknown time propagating undefined; `rankFirstHabitAnchors`; `spreadFirstHabitAnchors` on the sample day (Uống cốc nước, Ăn trưa, Ăn tối; 9 more in day order), unrated (the earliest timed entry of each part), one part only, an untimed entry taking the part above, the tie order, the weekday fallback, nothing eligible |
| `timeline.test.ts` | a two-deep chain stays contiguous after the anchor; siblings by stackOrder; moving the anchor entry moves the whole chain; prep line placement; gap item over 120 minutes; now marker only when bracketed; interpolation never sets a displayed time; collapsed run rules (not adjacent to a habit or now); nothing folds with no habit, or with one starting today or tomorrow, and the day folds from a habit's second day; sleep band minutes; orphan after a corrupted import; retired habits hidden while their check-ins survive in votes; `nextUp` |
| `commands.test.ts` | `createBookends` makes both bookends once, without times unless given (`wakeMin`, `sleepMin`); `archiveEntry` throws with dependents and re-anchors with `reanchorTo`; `retireHabit` lifts children; `reanchorHabit` cycle; `logDay` window; shrink and level-up append; `createHabitFromDraft` creates identity, tasks, startDate and stackOrder |
| `draft.test.ts` | `visibleSteps` auto-skip; missing keys per step; warning priority and `dismissed`; `canCommit` |
| `accumulation.test.ts` | `compound(0.01,365)` ≈ 37.78 (±0.01); `compound(-0.01,365)` ≈ 0.0255; `formatCompound` gives "37,8" and "0,03" |
| `validation.test.ts` / `migrations.test.ts` | malformed, newer version, missing optional fields defaulted; every fixture migrates and validates |
| `seed.test.ts` | the seed validates; H1–H7 states hold for each of 7 consecutive `today` values |
| `purity.test.ts` | grep ban as in the architecture |
| `copy.test.ts` | see §10 |

---

## 9. Design tokens (`src/styles/tokens.css`)

```css
:root {
  color-scheme: light;
  /* color */
  --color-paper: #F6F4FA;      /* Giấy: app background, faint lilac cast */
  --color-sheet: #FFFFFF;      /* Trang: sheets, inputs, sentence card, tab bar */
  --color-ink: #1D1A2B;        /* Mực: primary text */
  --color-pencil: #67647C;     /* Chì: secondary text, nodes, rating glyphs (5.2:1 on paper) */
  --color-violet: #5A3CB4;     /* Mực tím: tally, built habits, primary button, focus (7.0:1 on paper) */
  --color-on-violet: #FFFFFF;  /* 7.7:1 */
  --color-spine: color-mix(in srgb, var(--color-pencil) 45%, transparent);
  --color-border: color-mix(in srgb, var(--color-pencil) 30%, transparent);
  --color-sleep-band: color-mix(in srgb, var(--color-pencil) 8%, transparent);
  --color-amber-text: #8A5300; /* missed-twice block only */
  --color-amber-bg: #FFF3DC;
  --color-scrim: rgb(29 26 43 / 0.40);
  --grid-minor: color-mix(in srgb, var(--color-violet) 10%, transparent);
  --grid-major: color-mix(in srgb, var(--color-violet) 22%, transparent);
  --shadow-sheet: 0 -8px 24px rgb(29 26 43 / 0.12);
  --shadow-lift: 0 14px 28px rgb(29 26 43 / 0.28);   /* a card picked up and dragged (O4) */
  /* v1.1: inner colour of hollow (pencil) tally strokes. Overlay.module.css sets it to
     var(--color-sheet) on .sheet and .confirm (§13.5) */
  --tally-surface: var(--color-paper);

  /* type (Be Vietnam Pro only) */
  --font-ui: 'Be Vietnam Pro', system-ui, sans-serif;
  --text-question: 600 1.75rem/2.375rem var(--font-ui);  /* 28/38 */
  --text-title: 600 1.375rem/1.875rem var(--font-ui);    /* 22/30 */
  --text-sentence: 500 1.25rem/1.875rem var(--font-ui);  /* 20/30 */
  --text-section: 600 1.0625rem/1.5rem var(--font-ui);   /* 17/24 */
  --text-input: 400 1.0625rem/1.5rem var(--font-ui);     /* 17/24, no iOS zoom */
  --text-body: 400 1rem/1.5rem var(--font-ui);           /* 16/24 */
  --text-meta: 400 0.875rem/1.25rem var(--font-ui);      /* 14/20: times, places, reasons */
  --text-small: 500 0.8125rem/1.125rem var(--font-ui);   /* 13/18: tally count, tab labels, "mới" */

  /* space (8px grid) */
  --space-1: 4px; --space-2: 8px; --space-3: 12px; --space-4: 16px;
  --space-5: 24px; --space-6: 32px; --space-7: 48px;
  --gutter: 16px;

  /* radius hierarchy: small inputs < buttons < sheets */
  --radius-sm: 8px;    /* inputs, chips, sentence card, dialogs' inner fields */
  --radius-md: 12px;   /* buttons */
  --radius-lg: 20px;   /* sheet and dialog top corners */
  --radius-full: 999px;/* check control, nodes */

  /* motion */
  --dur-press: 80ms;
  --dur-fill: 120ms;
  --dur-expand: 160ms;
  --dur-sheet: 200ms;
  --dur-stroke: 220ms;
  --dur-open: 240ms;
  --dur-orchestrated-max: 800ms;
  --ease-out: cubic-bezier(.2, .8, .2, 1);

  /* layout */
  --col-max: 430px;
  --tap-min: 44px;
  --check-hit: 48px;
  --z-sheet: 20; --z-toast: 30; --z-pill: 10;
  --inset-top: max(env(safe-area-inset-top), var(--native-inset-top, 0px));
  --inset-bottom: max(env(safe-area-inset-bottom), var(--native-inset-bottom, 0px));
}

@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    color-scheme: dark;
    --color-paper: #14121D;
    --color-sheet: #1E1B2B;
    --color-ink: #ECEAF6;
    --color-pencil: #A3A0BA;     /* 6.6:1 on sheet */
    --color-violet: #A890FF;     /* 7.1:1 on paper, 6.5:1 on sheet */
    --color-on-violet: #14121D;
    --color-amber-text: #F0B65C;
    --color-amber-bg: #2B2214;
    --color-scrim: rgb(0 0 0 / 0.55);
    --grid-minor: color-mix(in srgb, var(--color-violet) 16%, transparent);
    --grid-major: color-mix(in srgb, var(--color-violet) 30%, transparent);
    --shadow-sheet: 0 -8px 24px rgb(0 0 0 / 0.50);
    --shadow-lift: 0 14px 28px rgb(0 0 0 / 0.55);
  }
}
:root[data-theme="dark"] { /* identical block to the one above */ }
```

**`base.css`**
- `html { lang: vi }` is set in `index.html`.
- `body { background: var(--color-paper); color: var(--color-ink); font: var(--text-body); }`.
- Every interactive control gets `touch-action: manipulation`.
- **Focus ring.** `:focus-visible { outline: 2px solid var(--color-violet); outline-offset: 2px; }`. Violet-filled controls use a double ring: `box-shadow: 0 0 0 2px var(--color-sheet), 0 0 0 4px var(--color-violet); outline: none;`.
- **Times** use `font-variant-numeric: tabular-nums` inside a fixed-width right-aligned box (40px), so alignment holds whether or not `tnum` survived subsetting.
- No `text-transform: uppercase` and no letter-spacing changes anywhere.

**Ô-li grid** (`Tally.module.css`). It is applied only to tally containers, never to the page or rows, and the grid element is `aria-hidden`:
```css
.grid {
  background-image:
    linear-gradient(var(--grid-major) 1px, transparent 1px),
    linear-gradient(90deg, var(--grid-major) 1px, transparent 1px),
    linear-gradient(var(--grid-minor) 1px, transparent 1px),
    linear-gradient(90deg, var(--grid-minor) 1px, transparent 1px);
  background-size: 32px 32px, 32px 32px, 8px 8px, 8px 8px;
  background-position: 0 4px;
}
```

**Tally SVG**
- Strokes are 2.5px, `stroke: var(--color-violet)`, `stroke-linecap: round`.
- Stroke order inside a group is left, top, right, bottom, then the diagonal from bottom-left to top-right.
- Each stroke has `strokeJitter(checkInKey)` applied.
- A group square aligns to grid lines: in the strip, y 4–20 and x at multiples of 8.
- The newly added stroke animates `stroke-dashoffset` over `--dur-stroke`.
- Contrast: Mực tím strokes are 7.0:1 on paper light and 7.1:1 on paper dark (≥3:1 required).
- **v1.1, `ink="pencil"`** (the avoidance pile, §13.5). No ô-li grid. Two path groups: every outer 4px `--color-pencil` path first, then every inner 1.5px `var(--tally-surface)` path, so overlapping strokes merge into one hollow outline. The count is Chì. The Mực tím tally stays exclusive to votes.

**Motion**
- **Responses only:**
  - press: scale .96, `--dur-press`;
  - check fill: `--dur-fill`;
  - stroke draw: `--dur-stroke`;
  - row expand: `--dur-expand`;
  - sheet: translateY `--dur-sheet`;
  - toast: fade `--dur-fill`;
  - rating auto-advance: 200ms (420ms on the first run, while the card flies into its jar).
- **Onboarding drawings** (2026-10-26) are the one place where things move unasked: each drawing plays once, and a few idle touches repeat while the step waits (§4, "Onboarding drawings and motion"). Their colours are the `--art-*` group, set for light and dark like the rest; outside `features/onboarding` only the step header's last number uses it. The jars add `--art-lid`, `--art-lid-deep`, `--art-sand`, `--art-sand-deep` and `--art-label`. O4's playing cards use `--art-card-*`, `--art-moon` and one sky, sun and hill set per part of the day (`--art-sky-morning`, `--art-hill-noon-deep` …), defined in light `:root` only, so a card looks the same in both themes.
- **The one orchestrated moment** plays after `Bắt đầu`:
  1. Scroll the anchor to 35% height (`--dur-open`).
  2. Rows below translate open by the new row's height (`--dur-open`).
  3. The branch path draws (180ms).
  4. The new row fades in with "mới" (160ms).

  The total is capped at `--dur-orchestrated-max` (800ms). Input is never blocked. Any pointerdown, keydown or wheel finishes it instantly.
- **`prefers-reduced-motion: reduce`:** every transform and draw becomes a 100ms opacity fade or nothing, and scrolling is instant.

**Sound** (`platform/sound.ts`; 2026-10-28: an HB pencil on paper, picked by ear over a soft 2B, a hard 2H, a wooden set and a bell set)
- Made in the browser with Web Audio, so nothing is downloaded; without Web Audio there is no sound and no switch. Each cue follows a tap, the only time a browser starts audio. On iOS the audio session is `ambient`: the silent switch mutes the cues and music already playing goes on. Cues play only while `settings.sound` is on (Cài đặt, "Âm thanh khi ghi lại", default on), alongside haptics, never instead of them.
- The pencil: one second of paper grain (noise whose loudness jumps every 0.4–2.4 ms, with a rare crackle) through a high-pass at 1.2 kHz, a +7 dB peak at 3.5 kHz and a low-pass at 8 kHz, at 0.75 of full volume. A stroke is loudest and brightest midway and starts with a 35 ms knock of the lead touching down.

| Cue | When | Sound |
|---|---|---|
| `stroke` | A habit logged (T1 check, `Đã làm` on the habit sheet); the sound switch turned on | One 150 ms stroke |
| `square` | That habit was the last active one still pending today (`isLastPending`) | Four 150 ms sides 40 ms apart, then a 220 ms diagonal: a tally square |
| `check` | `Vừa tránh được` on the row or the plan sheet | 70 ms down, then 140 ms up |
| `erase` | A done habit un-checked (T1 re-tap, `Bỏ đánh dấu`), `Bỏ ghi` on the plan sheet, any toast's `Hoàn tác` | An eraser, four rubs in 340 ms |
| `dropHigh`, `dropMid`, `dropLow` | O4's first run: a card lands in Có giúp, Không giúp, cũng không cản or Đi ngược, 380 ms into its 420 ms flight (at once under reduced motion) | A soft thud, then a 60 ms stroke, from higher to lower |

- Nothing else makes a sound: a rest day, `Bỏ ghi nghỉ`, a slip, and every other screen stay quiet.

**Fonts** (`styles/fonts.ts`)
```ts
import '@fontsource/be-vietnam-pro/latin-400.css';
import '@fontsource/be-vietnam-pro/vietnamese-400.css';
import '@fontsource/be-vietnam-pro/latin-500.css';
import '@fontsource/be-vietnam-pro/vietnamese-500.css';
import '@fontsource/be-vietnam-pro/latin-600.css';
import '@fontsource/be-vietnam-pro/vietnamese-600.css';
```
- Package `@fontsource/be-vietnam-pro@5.3.0` (OFL-1.1, static weights). The vietnamese subset covers Ă Đ Ĩ Ũ Ơ Ư and U+1EA0–1EF9, so latin-ext is not imported.
- Line height is ≥1.3 on every role.

**`index.html` theme colors:** light `#F6F4FA`, dark `#14121D`. The manifest uses `background_color: '#F6F4FA'` and `theme_color: '#5A3CB4'`.

**Icon** (`public/icon.svg`): one Mực tím tally group (square plus diagonal) on Giấy, in a rounded square.

---

## 10. Tech

**Dependencies:** exactly the architecture's §1 pins, with `@fontsource-variable/fraunces` removed.
- Runtime: react, react-dom 19.3.1; wouter 3.13.0; zustand 5.0.15; idb-keyval 6.3.0; workbox-window 7.4.1 (shipped through the PWA register module); @fontsource/be-vietnam-pro 5.3.0.
- Dev: as listed in the architecture.
- Install with `npm ci`. `.npmrc` sets `save-exact`, `min-release-age=14` (the 14-day cooling-off rule), `ignore-scripts=true` and `allow-git=none`, and `package.json` `devEngines` requires Node `^24.0.0 || >=26.0.0` and npm `>=11.11.0`, both with `onFail: "error"`. npm older than 10.9 ignores `devEngines` and also skips `min-release-age` and `allow-git` without a warning, so these rules hold only when npm 11.11 or later runs the command. Node 24.22.2 is recommended for its security fixes but not required. The architecture's §1 has the security exception (`--min-release-age=0` for one vetted fix, named in the commit), the vite floor of 8.3.3, the plain `npm audit` rule and the date (2026-11-05) from which the remaining `^`/`~` ranges are pinned.

**Scripts and config:** as in the architecture (§1 and §9), with these changes:
- `manifest.name/short_name = 'Nếp'` and `lang: 'vi'`.
- Theme colors as in §9.
- The CSP plugin (`build/csp.ts`) is production-only. It writes the architecture §9 policy as a `<meta>` right after the charset, with the sha256 of the inline theme script computed on each build, and runs after VitePWA. The host adds the headers a `<meta>` cannot carry, and the app is deployed only on a dedicated origin (architecture §9 "Deploy").
- `dev` and `preview` listen on localhost only; `dev:lan` and `preview:lan` add `--host` for the phone on a trusted Wi-Fi. Under `dev:lan` a peer on that network can still read the project source and alter what the phone loads over plain HTTP, so the phone uses the sample data. The dev-only `build/devGuards.ts` answers 403 to every `/__open-in-editor` request that does not come from a loopback address (`127.0.0.1`, `::1`, `::ffff:127.0.0.1`), and to one whose `Sec-Fetch-Site` is anything but `same-origin` or missing.
- The vitest projects are `domain` (which also runs `build/**/*.test.ts`) and `ui`.

**Routing mode:** wouter `useHashLocation`, `base: './'`.

**File plan**

```
index.html                         lang="vi", viewport-fit=cover, interactive-widget=resizes-content, theme-color, no-flash theme script
vite.config.ts                     base './', react, VitePWA (prompt, manual register), CSP build plugin after it, dev /__open-in-editor guard, no server.host, vitest projects
build/csp.ts                       production CSP meta: policy, sha256 of the inline script(s), cspPlugin (+ csp.test.ts)
build/devGuards.ts                 dev-only guard: 403 on /__open-in-editor unless loopback and not cross-site (+ devGuards.test.ts)
.npmrc                             save-exact=true, min-release-age=14, ignore-scripts=true, allow-git=none
.oxlintrc.json                     react, typescript, oxc, jsx-a11y; no-restricted-globals alert/confirm/prompt
tsconfig.app.json                  strict, noUncheckedIndexedAccess, noImplicitOverride, erasableSyntaxOnly, types
public/icon.svg                    source icon (tally group)
public/pwa-192x192.png             generated by npm run icons, committed
public/pwa-512x512.png             generated, committed
public/maskable-icon-512x512.png   generated, committed
public/apple-touch-icon-180x180.png generated, committed
README.md                          run, test, backup advice, Capacitor phase-2 checklist

src/main.tsx                       import styles+fonts, openKV, hydrate, render <App>, registerSW when web
src/config.ts                      APP_NAME 'Nếp', STORAGE_PREFIX 'nep:', APP_VERSION, default thresholds

src/domain/types.ts                all types in §7
src/domain/errors.ts               DomainError + codes
src/domain/time.ts                 DateKey/Minute helpers, logical day, isLoggable, startDateFor; v1.2 weekStart, logicalDateOf; dayPartAt
src/domain/schedule.ts             schedule sets, covers, intersect, effective-dated lookups, isScheduled
src/domain/text.ts                 Vietnamese normalisation, detectors, parseTimedLine, parseClock, splitCompound, suggestions
src/domain/scorecard.ts            ordering, insertAfter, placeByTime, outOfOrder, beforeWake, afterSleep, inversions, counts, gapPx
src/domain/anchors.ts              candidates, ranking, first-habit ranking and spread over the day, cycle, chain, tail, reanchor, issues
src/domain/timeline.ts             buildTimeline, nextUp
src/domain/rhythm.ts               dayStatus, todayState, rhythm, recent, recoveries, canAnchor, upgrade, calendar, pending
src/domain/away.ts                 awaySpan (T1 away card), withPause
src/domain/reminder.ts             reminderMin, reminderAskDue, reminderIcs (T3b)
src/domain/votes.ts                votes, pace, voteStrokes, votesByIdentity, tallyLayout, strokeJitter, identitySummaries, habitsInDayOrder
src/domain/accumulation.ts         compound
src/domain/commands.ts             all commands in §8.11 (re-exports breakCommands and reflectCommands)
src/domain/feel.ts                 v1.2: FEELS, feelOn, recentFeels, feelSignal, levelAdvice, feelAskDue (§14.6)
src/domain/review.ts               v1.2: reviewWeek, weekRange, isReviewable, reviewOffered, canOpenReview, weekHabit, weekSummary, reflectHistory
src/domain/scorecardRuns.ts        v1.2: runsInOrder, latestRun, previousRun, snapshotEntries, runCounts, rerunDue, matchRuns, scorecardDiff
src/domain/reflectCommands.ts      v1.2: setFeel, recordWeeklyReview, dismissWeeklyReview, recordScorecardRun
src/domain/draft.ts                visibleSteps, validateStep, canCommit, draftToHabit, oneAtATimeNudge
src/domain/validation.ts           AppData/BackupFile guards + defaults
src/domain/migrations.ts           MIGRATIONS, migrate, BASELINE_RUN_ID
src/domain/seed.ts                 makeDemoData
src/domain/empty.ts                emptyData(ctx)
src/domain/__fixtures__/v1.sample.json   fixture for migration tests (v2.sample.json since v1.1, v3.sample.json since v1.2)
src/domain/*.test.ts               tests in §8.12, plus purity.test.ts

src/copy/vi.ts                     every UI string (as const + interpolation fns), grouped by screen; about.* cards
src/copy/vi/review.ts              v1.2: R1 and the Ngày offer (§14.7); vi/scorecardRun.ts: S1–S3
src/copy/sentences.ts              planSentence, placePhrase, identityLine, identityParts, peopleParts, voteLine, lowerFirst, reasonLine
src/copy/reviewLines.ts            v1.2: recentFeelsText, habitWeekLine, planWeekLine
src/copy/format.ts                 formatMin, parseHHmm, formatDateVi, formatDuration, formatCompound, scheduleLabel, relativeDays, formatDayMonth
src/copy/copy.test.ts              banned-phrase, spelling, metaphor, emptiness lint; v1.2 reflection rules over reviewLines samples

src/store/appStore.ts              zustand: status, profile, data, saveState, storageKind, undo, apply (undoLabel, v1.2 extendUndo and keepOnUndo), revertUndo, switchProfile, replaceAll
src/store/persistence.ts           hydrate, debounced save, flush, retry, cross-tab, backups, export/import helpers
src/store/selectors.ts             useTimeline, useHabitStats, useIdentitySummaries, useAnchorCandidates, usePendingConfirmations;
                                   v1.2 useWeekSummary, useReviewOffer, useReflectHistory, useRunDiff, useCheckInFeel
src/store/draftStore.ts            HabitDraft state persisted under nep:draft; startDraft, patchDraft, clearDraft
src/store/uiStore.ts               transient UI: expandedRuns, toast (v1.2 feel choices), insertion animation target
src/store/*.test.ts                hydrate/save/flush/profile/undo/import round-trip

src/platform/env.ts                isNative, isIOS, isStandalone
src/platform/kv.ts                 KVStore + openKV (idb → localStorage → memory)
src/platform/clock.ts              useClock (30s aligned tick, visibility, resume), makeCtx
src/platform/ids.ts                newId with getRandomValues fallback
src/platform/haptics.ts            tap(): navigator.vibrate?.(10) when settings.haptics
src/platform/sound.ts              playCue(): a pencil on paper (Web Audio) when settings.sound; canPlaySound
src/platform/files.ts              exportJson (Web Share files → <a download>), pickJsonFile
src/platform/sw.ts                 registerSW + update toast gating
src/platform/lifecycle.ts          onHide(flush), onResume(refresh)
src/platform/persist.ts            requestPersist(): once per session; again at every launch of the installed app
src/platform/kv.test.ts            probe fallbacks with fake-indexeddb

src/styles/tokens.css              §9 tokens
src/styles/base.css                reset, body bg, focus, reduced motion, tabular time box
src/styles/fonts.ts                six subset imports

src/ui/Button.tsx(+.module.css)    primary/secondary/text; aria-disabled with missing-reason slot
src/ui/IconButton.tsx              44px icon-only button with label
src/ui/Field.tsx                   label + hint + error wiring (aria-describedby/invalid)
src/ui/TextInput.tsx               17px input, optional fixed prefix ("Tôi là người")
src/ui/TimeInput.tsx               native time input wrapper
src/ui/Segmented.tsx               radiogroup segmented control
src/ui/ScheduleField.tsx           segmented + custom day chips
src/ui/ChipRow.tsx                 chips wrapping over at most `lines` lines with a "+n" chip, or a 3-column grid under a question (in Field.tsx)
src/ui/Sheet.tsx                   <dialog> bottom sheet tied to a route
src/ui/Dialog.tsx                  centered <dialog> for confirms (no window.confirm)
src/ui/Toast.tsx                   role=status toast with up to 2 actions; v1.2 the three feel choices (in Overlay.tsx)
src/ui/StepHeader.tsx              back, progress bar or numbered steps with accurate aria-label, close
src/ui/PinnedFooter.tsx            sticky footer above keyboard/safe area
src/ui/EmptyState.tsx              text + action
src/ui/Banner.tsx                  persistent warning banner (storage, demo, v1.2 review offer; action ariaLabel)
src/ui/Tally.tsx(+.module.css)     SVG tally on ô-li grid, sizes strip/block/field
src/ui/CheckControl.tsx            28px shape per state in 48px hit area, aria-pressed
src/ui/ErrorBoundary.tsx           fallback with "Tải dữ liệu gốc"
src/ui/VisuallyHidden.tsx          sr-only text
src/ui/Icon.tsx                    inline SVG icons: 24px grid, 2px round strokes, never filled (2026-10-24)
src/ui/activityIcons.tsx           the 73 activity icons of the timeline, same pen (2026-10-25)
src/ui/iconSections.ts             their nine picker groups, in order
src/domain/activityIcon.ts         icon keys, keywords, autoIcon and shownIcon (2026-10-25)
src/features/scorecard/IconPicker.tsx  the Biểu tượng page of T1a and T1b

src/app/App.tsx                    Router(hash), status gates (recovery/readOnly), route table, guards
src/app/AppShell.tsx               phone column, safe areas, tab bar visibility
src/app/TabBar.tsx                 Ngày / Bản thân / Cài đặt
src/app/routes.ts                  path constants, typed navigate, closeSheet()
src/app/StatusScreens.tsx          Recovery and ReadOnly screens

src/features/onboarding/Welcome.tsx      O1 incl. iOS block
src/features/onboarding/ListPass.tsx     O2 with its two opening time questions (also used by /edit-day, and by /scorecard/again in v1.2)
src/features/onboarding/IdentityStep.tsx O3
src/features/onboarding/RatePass.tsx     O4 (also used by /edit-day/rate, and by /scorecard/again/rate in v1.2)
src/features/onboarding/Summary.tsx      O5: count tiles, first-habit suggestions, the Bớt row, the way out
src/features/onboarding/AnchorSuggestions.tsx  first-habit cards and "{n} việc khác" (O5)
src/features/onboarding/chips.ts         memory-jogger chip data and day-part selection (dayPartAt from domain/time)
src/features/onboarding/sampleDays.ts    O2's four sample days and how one fits into the day as told
src/features/today/TodayScreen.tsx       T1 container, header, first-habit marks, scroll-on-open, jumps (now, top, Ngày's tab), sheets outlet
src/features/today/WaitingTray.tsx       the waiting tray: storage warning, backfill card, draft card, demo card (2026-10-25)
src/features/today/DraftResume.tsx       the draft card and its discard dialog
src/features/today/waiting.ts            waitingCount, quickNav, useWhere (IntersectionObserver), backfillRows
src/features/today/Timeline.tsx          renders TimelineItem[] as <ol>
src/features/today/EntryRow.tsx          entry row, its "+ Thói quen" pill
src/features/today/HabitRow.tsx          habit row with height budget, vote line swap, amber block
src/features/today/NowMarker.tsx         now line, and NowChip (its label as a button: the header, the pill)
src/features/today/GapRow.tsx            compressed gap, collapsed run, sleep band
src/features/today/AwayCard.tsx          the away card of the waiting tray (markAway, declineAway)
src/features/today/ReminderAskCard.tsx   the one-time reminder card of the waiting tray
src/features/today/BackfillBlock.tsx     pending confirmations: the list (v1.2: showLater, R1), the one-day card on Ngày (mode 'one')
src/features/today/JumpPill.tsx          the floating pill: "↑ n" to the tray, "Bây giờ" to the now line
src/features/today/insertion.ts          orchestrated insertion controller (cap, interrupt, reduced motion)
src/features/scorecard/EntrySheet.tsx    T1a
src/features/scorecard/ReanchorDialog.tsx delete-with-dependents dialog
src/features/scorecard/EditDay.tsx       T4 wrapper around ListPass/RatePass
src/features/scorecard/rerun.ts          v1.2: useStartRerun, the S3 exit
src/features/scorecard/RunDiff.tsx       v1.2: S3 (RunDiffScreen)
src/features/review/start.ts             v1.2: useOpenReview
src/features/review/guards.ts            v1.2: mount-time guards for #/review and #/review/:week
src/features/review/ReviewRedirect.tsx   v1.2: #/review
src/features/review/WeeklyReview.tsx     v1.2: R1 frame, with IdentityWeek, PlanWeekRows, DayBlock, NotesFields
src/features/review/ReviewOffer.tsx      v1.2: the Ngày foot offer
src/features/wizard/WizardLayout.tsx     frame, live sentence, step routing
src/features/wizard/StepIdentity.tsx
src/features/wizard/StepBehavior.tsx
src/features/wizard/StepTiny.tsx
src/features/wizard/StepAnchor.tsx       picker, collapsed prefill, warnings
src/features/wizard/StepReview.tsx       summary, levers disclosure, start
src/features/wizard/LeversFields.tsx     four laws + motive fields (also used in edit)
src/features/habit/HabitSheet.tsx        T1b main page, its four items and the page routing
src/features/habit/ProgressPage.tsx      Tiến độ: the count over the week
src/features/habit/DotCalendar.tsx       this week's marks, the three-mark legend, earlier weeks, day menu
src/features/habit/LevelSection.tsx      Cường độ, shrink/upgrade dialogs; v1.2 advice lines and buttons
src/features/habit/LeversChecklist.tsx   Mẹo cho dễ làm: four levers, the motive, setup tasks
src/features/habit/ManagePage.tsx        Chỉnh thói quen: actions and anchor issues
src/features/habit/FeelGroup.tsx         v1.2: Hôm nay feel toggles
src/features/habit/HabitEdit.tsx         T1c
src/features/identities/IdentitiesScreen.tsx  T2
src/features/identities/IdentityDetail.tsx    T2a
src/features/identities/ReflectSection.tsx    v1.2: Bản thân top row and "Nhìn lại"
src/features/settings/SettingsScreen.tsx      T3
src/features/settings/ImportFlow.tsx          T3a
src/features/settings/ReminderScreen.tsx      T3b
src/features/about/AboutList.tsx              A
src/features/about/AboutCard.tsx              A1
src/features/**/*.test.tsx                    component tests per §11

src/test/setup.ts                  jest-dom/vitest, fake-indexeddb/auto, matchMedia stub, dialog polyfill
src/test/a11y.ts                   expectNoAxeViolations
src/test/factories.ts              fixed-id builders
src/test/renderApp.tsx             App with memory KV and fixed clock
e2e/app.spec.ts                    optional Playwright at 390x844 light/dark, offline reload, axe
```

**Copy lint (`copy.test.ts`).** It walks every string and template output in `vi.ts`:
- Every string is non-empty.
- **Banned case-insensitively:** chuỗi, streak, đừng bỏ cuộc, thất bại, làm hỏng, ngày liên tiếp, 21 ngày, 66 ngày, TODO, đang phát triển, sắp ra mắt, coming soon, lorem, xuất bản, Hợp nhất (as a standalone heading), hạt, dòng ngày.
- `%` is banned except under `about.*`.
- A day-counter pattern `/\d+\s*ngày liền/` is banned.
- **Spelling style:** `/(o[áàảãạ]|o[éèẻẽẹ]|(?<!q)u[ýỳỷỹỵ])(?!\p{L})/iu` is banned, enforcing "Thỏa", "Xóa", "khỏe", "Hủy". The `(?<!q)` lookbehind (v1.1, §13.7) exempts "qu", whose "u" belongs to the consonant, so "quý" and "quỹ" are not flagged.
- No string contains " · " or " — ".
- No word of 3+ letters is fully uppercase.
- **v1.2 reflection copy** (§14.7). `vi.review`, `vi.scorecardRun`, `vi.habit.feel` and `vi.identities.reflect` are walked area by area, and the outputs of `habitWeekLine`, `planWeekLine` and `recentFeelsText` are linted over samples that cover every branch. On top of the rules above, they never contain an "n trong 7" (or "n/7") and never end a sentence with two stops.

**PWA / Capacitor notes**
- The architecture §9 rules apply unchanged: hash routing, `base: './'`, `platform/*` isolation, no alert/confirm/prompt/beforeunload/window.open, no notifications, the SW disabled when native, the safe-area variables, `100dvh`, and lifecycle wiring.
- In phase 2, Android `backButton` closes an open `<dialog>` first, then goes one wizard step back via history, then minimises.
- Moving web data to native is export then import, which is reachable from O1.

---

## 11. Build order and acceptance criteria

**Build order.** This is the architecture's M0–M8, with these adjustments:
- M2 adds `copy/vi.ts` with all strings from this spec.
- M4 adds `Tally`, `CheckControl`, `PinnedFooter`, `Banner`, `Dialog`.
- M5 builds onboarding O1–O5 and the T1 entry-only timeline.
- M6 builds the wizard (5 steps), HabitRow, CheckControl, BackfillBlock, JumpPill, insertion, and the habit sheet.
- M7 builds Bản thân, Cài đặt + import, Sửa ngày, About.
- M8 does PWA, axe and the e2e pass.
- Each milestone ends green on `npm run check`.

**Acceptance checklist** (browser at 390×844, light and dark, plus reduced motion where noted):

Onboarding and first run
- [ ] A fresh profile opens O1. On an iOS Safari user agent outside standalone, the add-to-home-screen block shows before any input.
- [ ] O1 has "Khôi phục từ tệp" and "Xem thử với dữ liệu mẫu". Both work before onboarding.
- [ ] O2 opens with "Thức dậy" and "Đi ngủ" showing "--:--" and asks "Mấy giờ bạn thức dậy?" over six time chips in a 3 × 2 grid that fits a 320px screen; the keyboard stays closed. Tapping 06:30 sets it and asks "Mấy giờ bạn đi ngủ?"; tapping 23:00 opens the keyboard on "Việc tiếp theo". A double tap on 06:30 answers only the wake question. "sớm" in the time field shows "Chưa đọc được giờ, thử gõ 6h20", and a screen reader says it. "23h đọc sách" at the bed time question adds "Đọc sách" just before "Đi ngủ" while the caret stays in the morning. Reloading after the first answer asks only the second.
- [ ] Then "6h45 đánh răng" + Enter adds "06:45 Đánh răng" and keeps the keyboard and focus. "đọc sách 20 phút" gets no time. "23h30 đi ngủ" changes the bed time and adds no line.
- [ ] The suggestion row is one line ending in "+n", which opens every suggestion left by part of the day, each once. Used chips disappear.
- [ ] "dậy và tắm" offers the split. A time earlier than an entry above shows "Sớm hơn việc ở trên (…)." with `Chuyển lên`. "6h20 uống cốc nước" typed at the end of the day asks one question, "Sớm hơn giờ dậy (06:30).", and `Dậy lúc 06:20` moves the line up with the toast "Đã xếp “Uống cốc nước” sau “Thức dậy”" while the next line still goes at the end. "23h30 tắt đèn" asks "Muộn hơn giờ ngủ (23:00).". `Giữ nguyên` is Chì and stays on the same row as the fix at 320px.
- [ ] Reloading mid-O2 resumes O2 with every entry.
- [ ] The first-run order is list, then identity, then rate. The progress label reads "Bước n trên 3".
- [ ] O4 rating buttons stay in place for every entry, auto-advance, and "Quay lại" re-rates the previous entry. Skipping the identity shows "Về lâu dài, việc này có giúp bạn không?".
- [ ] O5 shows the count tiles without the bookends and up to 3 cards, one per part of the day where it can. Tapping one opens the wizard with the anchor prefilled. `{n} việc khác` lists the rest. With '−' entries, the Bớt row names them.

Home
- [ ] The home header shows the date and the identity line. There is no "+ − =" tally on home.
- [ ] Ngày draws no rating glyph beside an entry; the rating is in the row's accessible name.
- [ ] With no habit, Ngày shows every entry, "Chạm + để thêm thói quen đầu tiên." and "+ Thói quen" on up to three rows, the O5 picks. A tap opens the wizard with that entry prefilled. The line and the pills go with the first habit, and the day starts folding on that habit's second day. `#/suggest` lands on `#/`.

Wizard
- [ ] From the home entry row to the saved habit takes ≤7 taps with one identity and an anchor that has a location. The identity step is skipped and the progress reads "Bước 1 trên 4".
- [ ] The wizard cannot be swiped away. Browser back goes one step back. "Đóng" keeps the draft, and home shows its card, "Đang thêm dở".
- [ ] A disabled primary explains what is missing when tapped.
- [ ] A vague anchor ("Giờ làm việc") warns with a keep option. A weekday anchor for a daily habit offers "Chỉ làm ngày làm việc", "Chọn việc khác" and "Vẫn chọn". At most one warning shows at a time.
- [ ] An event anchor produces "Khi chuông báo thức reo, tôi sẽ …".
- [ ] "Hấp dẫn" and "Thỏa mãn" prompts differ as specified, and "Mong muốn" is its own field.
- [ ] After "Bắt đầu", the insertion completes in ≤800ms. A tap mid-animation finishes it instantly. With reduced motion it is a fade and an instant scroll.

Timeline geometry and check-off
- [ ] The habit sits directly after its anchor. A chained habit shares the same x column with no indent.
- [ ] The check control is at the right edge: a 48px hit area, with an 8px gap to the label hit area. "Tay trái" mirrors it.
- [ ] One tap on the check gives the filled shape, a new stroke, "+1 phiếu cho người …" in place of the place line, and a toast with "Làm nhiều hơn" and "Hoàn tác". Row height does not change. A re-tap undoes it.
- [ ] Checking a habit on an unscheduled day adds a stroke and the total grows. "Nhịp gần đây" is unchanged.
- [ ] A habit row's seven dots never exceed one line, even with demo data. The count beside them equals `totalReps`, as "{n} lần".
- [ ] The ô-li grid appears only behind tallies, in both themes.
- [ ] A row shows at most label + 3 lines, except the amber block.
- [ ] `Bây giờ` beside the date goes to the now line. Scrolled away, the pill at the top shows `↑ n` once the waiting tray is scrolled past and something waits, and `Bây giờ` while both the now line and that chip are out of view and no jump is still scrolling; nothing floats over the date at the top. Ngày's tab tapped again moves between the now line and the top.
- [ ] Nothing waiting: no tray and no gap. The storage warning is the tray's first card, in full.
- [ ] Once a habit is past its first day, a run of 4 or more far-off entries collapses to "{n} việc khác".
- [ ] The now line appears only when bracketed by known times. Interpolated times are never shown.
- [ ] Gaps over 2h show "{n} tiếng". The sleep band reads "Ngủ khoảng {n} tiếng", never "giờ", which reads as a clock time.

Rhythm (verified with demo data)
- [ ] H5 shows the backfill card "Hôm qua chưa ghi" over the habit, with 3 one-tap answers, one day at a time with the count of days left; a double tap answers one day. "chưa làm" never appears for unconfirmed days.
- [ ] H3 shows "Hôm qua lỡ một lần, chuyện bình thường. …". H4 shows the amber block with cause wording, "Giảm cường độ", "Đổi việc gắn vào", "Tạm dừng" and "Giữ nguyên, hôm nay tôi làm".
- [ ] Marking a demo habit's two latest days unlogged turns the amber block into confirmation rows. No shrink suggestion appears until both days are answered "Không làm".
- [ ] Each check state differs by shape: pending, pending-after-miss, done, skipped, unscheduled, paused, before start.

Habit sheet and Bản thân
- [ ] The habit sheet shows "Tổng cộng n phiếu", "Nhịp gần đây: …" and "Đã quay lại ngay sau khi lỡ: …". There is no "lần gần nhất lỡ hai lần" metric anywhere.
- [ ] The calendar distinguishes done, more, missed, unconfirmed and skipped by shape. Cells within 7 days are editable.
- [ ] "Giảm cường độ" is always visible. On demo H1, "Tăng cường độ" appears. A newly shrunk level hides it until 21 days pass.
- [ ] While a habit is missed twice, Mức shows no `Tăng cường độ`.
- [ ] Bản thân shows the cumulative total as the headline and the rolling counts labelled "Nhịp gần đây".

Entry delete and re-anchor
- [ ] Deleting an entry that carries habits opens the re-anchor dialog. After the move, the habits sit after the chosen entry. Moving an anchor up or down moves its stack along.

Settings, import and storage
- [ ] "Sao lưu ra tệp" downloads or shares `nep-sao-luu-YYYY-MM-DD.json`.
- [ ] Import of a bad file shows "Nếp không đọc được tệp này. Hãy chọn tệp sao lưu có tên bắt đầu bằng “nep-sao-luu”.". A valid file shows the preview counts and replaces the data on confirm, and a `preimport` backup exists. A backup whose note is longer than 20,000 characters restores, with that note cut to 20,000.
- [ ] No text field takes more than 20,000 characters. `Xóa toàn bộ dữ liệu` leaves no `nep:backup:*` key in IndexedDB or localStorage.
- [ ] Blocking IndexedDB and localStorage (private mode simulation) shows the persistent memory banner. A forced write failure shows the save-error banner and the check-off stays visible.

Copy, accessibility and PWA
- [ ] No UI string contains: chuỗi, streak, %, xuất bản, Hợp nhất, hạt, dòng ngày, "Thoả". `npm run test:run` passes the copy lint.
- [ ] Every target is ≥44px. Focus rings are visible, and violet-filled buttons show the double ring. axe passes with no violations on every screen in light and dark.
- [ ] Only Be Vietnam Pro latin + vietnamese woff2 files load. Text such as "Ặ Ỗ ữ ệ" renders without clipping at every role.
- [ ] After the first load, an offline reload works. The manifest is present. The update toast never appears inside the wizard or onboarding.
- [ ] Desktop width shows a centered 430px column with no horizontal scroll at 320px either.

The v1.1 acceptance checklist is in §13.8, and the v1.2 one (weekly review, Scorecard re-run, feel rating) in §14.8.

---

## 12. Out of scope for v1, v1.1 and v1.2

- **Bad-habit tools:** v1 had none beyond the "Bớt một thói quen" About card. v1.1 ships Flow D (§13). These stay out, for the reasons in §13.1:
  - a user-named "fund" for avoidances;
  - pausing a plan;
  - the contract as an image (canvas/PNG);
  - logging avoidance or slips for past days;
  - a daily "Hôm nay có làm không?" or slip reminders;
  - charts of slips by feeling or time: out; the weekly review reports the week in sentences (§14.1);
  - plans on the bookends ("Thức dậy", "Đi ngủ");
  - more than one live plan on the same entry;
  - ending a plan automatically when the entry is re-rated;
  - counting avoidances as identity votes;
  - persisting the plan wizard draft;
  - the app sending anything to the partner.
- **Diagnostics:** the "Đâu là chỗ khó?" multi-step diagnosis. v1 has the inline cause-mapped amber block only.
- **Reflection:** values check-in, plateau card in context. v1.2 ships the weekly review and the Scorecard re-run with its snapshots and diff (§14); what stays out of them is listed in §14.1.
- **Refinements:** decisive-moment stars, "Thử nghiệm" tag, social-norm field, weekend or second-day templates, per-place view. v1.2 ships the Goldilocks feel rating (§14).
- **Interactions:** drag-and-drop reordering, long-press actions of any kind, placing mode with draggable slots.
- **Platform:** notifications sent by the app (push or local), widgets, lock-screen check-off; the only reminder is a calendar file the user adds to the phone's own calendar (T3b, 2026-11-05), and nothing leaves the device for it; the Capacitor wrap and native adapters (phase 2; packages listed in the architecture are not installed).
- **Data:** sync, accounts, backend, multi-device merge, import merge (import replaces only); analytics, telemetry, network requests of any kind.
- **Charts:** charts, sparklines, growth projections or any use of compounding math on user data. v1.2 keeps this ban (§14.1 "Decision on charts").

---

## 13. v1.1: Bớt một thói quen (Flow D)

This section is the build spec for v1.1 and replaces the Flow D outline in §5. Where it conflicts with §2, §3, §7, §8, §9 or §12, this section wins. §13.8 lists every place in the spec that has to be updated. Anything not mentioned here stays as it is in v1.

---

### 13.1 Scope and principles

**What v1.1 ships**

1. **Start point.** A plan to cut down one habit ("kế hoạch bớt"). It can be started only from an entry rated '−' on the Scorecard.
2. **A 3-screen plan wizard** (cue, levers, review). It writes down the cue and the need, then makes the habit harder through one-time changes to the environment: hide the cue, or add a step in the way.
3. **Review screen contents.** The review screen shows the identity link and the "Tôi không phải người …" sentence, both optional and not collapsed. A folded disclosure holds the reframe, the sentence to say out loud, the accountability partner and the consequence. The partner and consequence feed a habit contract that is shared as text.
4. **Avoidance control on Ngày.** A '−' row with a live plan gets a control that adds to a separate, hollow Chì pile of avoidances. The pile is never Mực tím and never counts as votes.
5. **Neutral slips.** The user records a slip from the plan sheet, with one optional question about the cue. A slip never removes a stroke.
6. **Two slips on consecutive scheduled days.** This opens a check that says the plan needs adjusting, never the person. It shows unfinished tasks and the slip notes, then offers the four levers and a replacement habit.
7. **Reviews.** The first review comes on day 7, then one every 28 days. It covers the tasks, which lever helped and whether the cue is still there. `Để sau` postpones it by a week.
8. **Replacement habit.** A hand-off to the existing habit wizard, anchored above the '−' entry (never on it), with suggestions that match the need.
9. **Other entry points.** Plans appear in Bản thân, and the About card `bot` gets the tool button `Chọn việc muốn bớt`.

**The single most important user outcome.** Within its first week, a '−' entry has at least one concrete one-time change made around it: a cue hidden or a step added, and ticked as done. The user also sees a count of avoidances that a slip never lowers. Everything else is optional.

**Principles (binding)**

- **Start from awareness, never a blank form.** The flow is reachable only from a '−' entry. Rows on Ngày carry no start control, so a '−' row stays a quiet observed entry. On the entry sheet the start is a secondary button, never the primary, because the app does not push the user to fix '−' entries.
- **Change the environment, not willpower.** The only required content is one one-time task. Every suggested task starts with a verb you do once. There is no willpower meter, no "nhịn được bao nhiêu giờ" and no daily question about the bad habit.
- **Track avoidance, not the bad act.** Ngày has a control for "vừa tránh được" only, and it looks the same all day, so it never reads as an unticked daily box. A slip is logged from the plan sheet, only when the user chooses to. Days with nothing logged count as neither a slip nor an avoidance.
- **Never miss twice applies to the plan, and the plan takes the blame.** One slip gets a neutral sentence. Two slips on consecutive scheduled days open the check, whose copy blames a weak lever and never the person. Past strokes are never removed.
- **Partner privacy.** The partner's name and the consequence never appear in the slip dialog, the two-slips check, the review or the row. Only the contract card and the Kém thỏa mãn hơn row show them.
- **Color rule.** The plan sits on an observed entry, so its row control, pile, lines and checkboxes use Mực and Chì only. Mực tím stays for what is being added to the day: the primary button, secondary button borders on sheets, focus rings, and the replacement habit, which is a normal habit row with a normal tally.
- **One at a time.** A second live plan on a different entry is allowed. In that case the review screen shows a pacing note.

**What stays out, and why**

| Out | Reason |
|---|---|
| A user-named "fund" for avoidances | It is a money metaphor that moves no money, and it would need one more field. The plain pile already makes avoidance satisfying |
| Pausing a plan | Days with nothing logged already count for nothing, so a pause would change no count and no check. It would only hide the one satisfying control. Ending a plan keeps its history |
| The contract as an image (canvas/PNG) | Vietnamese diacritics need the font loaded into canvas, and file sharing is uneven on iOS Safari. Text covers the job |
| Logging avoidance or slips for past days | Avoidance is recorded in the moment, as the immediate reward. Unlogged days are transparent, so there is nothing to back-fill |
| A daily "Hôm nay có làm không?" or slip reminders | That would track the bad act. Notifications are out globally (§12) |
| Charts of slips by feeling or time | Out (§14.1). The weekly review reports the week in sentences instead |
| Weekly review, Scorecard re-run diff | v1.2 (§14) |
| Plans on the bookends ("Thức dậy", "Đi ngủ") | A bookend's problem is its time, not a cue-and-response loop. The time is changed in Sửa ngày |
| More than one live plan on the same entry | One entry, one plan. A new plan becomes possible after the old one ends |
| Ending a plan automatically when the entry is re-rated | Re-rating can mean the plan is working. Ending is always the user's decision |
| Counting avoidances as identity votes | Color rule: votes and Mực tím mean something added to the day. The replacement habit carries the votes |
| Persisting the plan wizard draft | The wizard has 3 screens. A reload unwinds to where the wizard was opened. This avoids a second persisted draft key and its resume block |
| The app sending anything to the partner | There is no network (§12). Sharing goes through the system share sheet only |

---

### 13.2 Entry points and routes

**Where the flow starts.** A plan can start only from an entry with `rating === '-'`, no `role`, and no live plan (`canStartPlan` ok). This does not depend on `progress.ratedAt`: rating the entry '−' is itself the awareness step.

1. **Entry sheet (T1a).** It shows the secondary button `Bớt việc này` with a Phụ Chì helper under it.
2. **About card `bot`.** Its tool button `Chọn việc muốn bớt` opens B0 (`#/break/pick`), a full screen that lists the '−' entries.
3. **O5 (2026-10-25).** The row `Bớt một việc đi ngược` finishes onboarding, puts Ngày underneath, then starts the plan of the only '−' entry, or opens B0 when there are two or more (§4 O5).

The timeline row of a '−' entry without a live plan is unchanged.

**Shortest path: 6 taps, whatever the number of identities**

| Tap | Action |
|---|---|
| 1 | On `/`, tap the label of the '−' row "Lướt điện thoại trên giường". The entry sheet opens |
| 2 | `Bớt việc này` → `/break/new/:entryId/cue` ("Bước 1 trên 3"). The cue is already filled from the previous entry |
| 3 | `Tiếp` → `/break/new/:entryId/levers` |
| 4 | Tick "Chuyển cục sạc ra khỏi phòng ngủ" |
| 5 | `Tiếp` → `/break/new/:entryId/review` |
| 6 | `Bắt đầu bớt`. The plan is created and the user lands on Ngày, with focus on the row's avoid button |

**Route table** (hash routes, wouter `useHashLocation`, no query strings)

| Route | Screen | Guard (checked once, on mount) |
|---|---|---|
| `#/break/pick` | B0 Chọn việc muốn bớt, full screen, in the route Switch | The global onboarding guard |
| `#/break/new/:entryId/:step` | BW plan wizard, full screen. `:step` ∈ `cue`, `levers`, `review` | Entry unknown or archived → `/` (replace). `canStartPlan` returns `hasPlan` → `/break/:planId` (replace). Any other refusal → `/entry/:entryId` (replace). No draft, or `draft.entryId !== :entryId`: when the history entry carries `wizardBase`, `unwind(wizardBase)`, and if that lands anywhere other than `/entry/:entryId`, push `/entry/:entryId`; with no `wizardBase` (a deep link), replace with `/entry/:entryId`. An unknown step → `cue` (replace) |
| `#/break/:id` (`id !== 'pick'`) | B1 plan sheet over T1 | Unknown id, or a plan whose entry is deleted → `/` (replace). An ended plan opens in read-only history mode |
| `#/break/:id/:page`, `:page` ∈ `tien-do`, `cach-bot`, `thay-the`, `chinh` | A page of B1, the same sheet | As `#/break/:id`. An ended plan has no pages and shows its read-only page |
| `#/break/:id/edit/:part` | B2 edit one part, full screen. `:part` ∈ `who`, `cue`, `hide`, `attract`, `block`, `contract` | Unknown plan → `/`. Ended plan or unknown part → `/break/:id` (replace) |
| `#/break/:id/reflect` | B3 Nhìn lại, full screen | Plan not active, or `reviewDue` false → `/break/:id` (replace) |
| `#/break/:id/contract` | B4 Thẻ cam kết, full screen | Ended plan → `/break/:id`. Neither partner nor consequence → `/break/:id/edit/contract` (replace). Exception: the way back from B4's own `Sửa` (B4 marks its history entry before pushing B2). Then nothing is left to show, so B4 steps back to `/break/:id`. On that way back B4 also steps back after mount, when a field B2 left focused saves on unmount and clears the contract |

**Route matching and rendering**

- `/break/pick` and `/break/new/…` sit in the Switch before the TodayScreen branch.
- The TodayScreen branch matches `/break/:id` only when `id !== 'pick'`, and only when the path has no further segment.
- `/break/:id` belongs to the shared `TodayScreen` instance, like `/entry/:id` and `/habit/:id`, so the scroll position is kept. `TodaySheet` gains `{ kind: 'break'; id }`.
- Guards on B2, B3 and B4 run once on mount, using the `unknownAtOpen` pattern in `EntrySheet.tsx`. Every exit sets a `leaving` ref, as `Wizard.tsx` does, so that a command which changes the guarded state (for example `recordPlanReview` moving `reviewOn`) cannot redirect mid-action.

**History**

- **Wizard history.** The wizard uses the existing `wizardBase` history state. `Quay lại` goes back one step. On the first step, it returns to where the wizard was opened: the entry sheet or B0.
- **`useStartBreak(entryId)`.** It reuses an in-memory draft whose `entryId` matches, so going back from step 1 and tapping `Bớt việc này` again loses nothing. If a draft for another entry exists, `breakDraftHasContent` is true and that entry still exists, is not deleted and has no live plan, it first asks "Bỏ kế hoạch đang làm dở?" (`Bỏ` / `Làm tiếp`). `Làm tiếp` reopens that draft's wizard. A draft whose entry was re-rated since, so it is no longer −, is still asked about: `Làm tiếp` lands on that entry's sheet, where − and `Bớt việc này` reopen the same draft. A draft whose entry is gone, archived, or given a plan in another tab is dropped like an empty one. A profile switch, an import, `Xóa toàn bộ`, `Bắt đầu lại`, and the read-only and recovery screens drop the draft as they drop the habit draft. A cross-tab refresh keeps it.
- **`Đóng`.** When the draft has typed content, a dialog appears: "Bỏ kế hoạch đang làm dở?" with `Bỏ` and `Làm tiếp`. Otherwise the wizard is left directly. Either way, history unwinds to the base and the draft is cleared.
- **`Bắt đầu bớt`.** Sets the `leaving` ref, commits, clears the draft, unwinds to the base, then runs `go('/', { replace: true })` exactly as W-review does. Through a `uiStore` focus target (`setPlanStarted(entryId)`, the same pattern as `setInsertion`), the entry row scrolls to 40% of the viewport and its avoid button takes focus. Then the toast appears.
- **Update toast.** `UPDATE_TOAST_BLOCKED` in `src/store/persistence.ts` gains `'#/break/new/'`, so the update toast cannot appear mid-wizard and its reload cannot destroy the draft.

**How the plan is reached later**

- **The row on Ngày.** With a live plan, the label button opens `/break/:id`. B1's Chỉnh kế hoạch page has `Sửa việc này` → `/entry/:id` to reach the entry fields.
- **B1 ↔ entry sheet.** B1's `Sửa việc này` and `Đánh giá lại việc này` push the entry sheet with the history state `{ fromPlan: planId }`. The entry sheet's `Xem kế hoạch bớt` and "Kế hoạch trước" push B1 with `{ fromEntry: entryId }`. When the other sheet is directly underneath, the button goes back to it instead of pushing. One close then returns to where the first sheet was opened, as with B2 and B4. A page of B1 records `planBase`, the depth of B1's main page, and carries `fromEntry` over; `Sửa việc này` on a page passes `planBase` on to the entry sheet, so both ways unwind past the page.
- **Entry sheet.** With a live plan, a block at the top reads "Đang bớt việc này. Đã tránh {n} lần." with secondary `Xem kế hoạch bớt`. If the entry's latest plan has ended, the sheet shows the text button "Kế hoạch trước: đã tránh {n} lần" → `/break/:id`.
- **Bản thân.** Under each identity, after its habits, come 48px `RowButton`s "Bớt: {label}" with sub "Đã tránh {n} lần". Live plans without an identity, or whose identity is archived, go in a final group headed "Đang bớt".
- **B0.** Entries that already have a live plan show the sub "Đang bớt, đã tránh {n} lần" and open `/break/:id`.

**How it ends**

- **`Kết thúc kế hoạch`** is on B1's Chỉnh kế hoạch page and on B3 when the cue answer is "Gần như không còn". It opens the end dialog.
  - **After `Kết thúc`:** the row returns to a plain entry row. The plan stays as history, reachable from the entry sheet. The button that opened B1 is gone, so closing B1 puts focus on that row's label. Likewise, after `Để sau` removes the Line Q button, closing B1 puts focus on the row's avoid button.
  - **The ended sheet** shows `Đánh giá lại việc này` (→ `/entry/:id`).
  - **Dependents block.** Right after ending, when the entry anchors non-retired habits and `anchorAbove` resolves, the ended sheet also shows the dependents block (§13.4 B1).
- **Deleting the entry** (`Xóa việc này` on the entry sheet, or `Xóa` in Sửa ngày) when it has a live plan: no confirm, following v1's undo pattern. `archiveEntry` ends the plan in the same command. The toast reads "Đã xóa “{label}”. Kế hoạch bớt việc này cũng đã kết thúc." with `Hoàn tác`, which restores both. When B1 opened the entry sheet (`fromPlan`), the delete closes both sheets and any page of B1 (`unwind(planBase − 1)`), and lands where B1 was opened from, normally Ngày. B1 of a deleted entry would be a dead end.

---

### 13.3 Data model

**Final types** (`src/domain/types.ts`)

```ts
// ---------- break plan (v1.1) ----------
export type BreakFeeling = 'tired' | 'bored' | 'stressed' | 'anxious' | 'lonely' | 'neutral';
export type BreakNeed = 'stress' | 'rest' | 'entertainment' | 'connection' | 'avoidance' | 'other';
/** The four inverted laws, in law order. Also the edit route parts and the lever buttons. */
export type BreakLever = 'hide' | 'attract' | 'block' | 'contract';
export type PlanTaskLever = 'hide' | 'block';

export interface PlanTask {
  id: Id;
  text: string;
  doneAt?: ISODateTime;
  createdAt: ISODateTime;
}

export interface PlanEvent {
  date: DateKey;            // logical day (settings.dayStartMin)
  at: ISODateTime;
  type: 'avoided' | 'slip';
  cueNote?: string;         // slip only
}

export interface PlanReview {
  on: DateKey;
  at?: ISODateTime;                             // when it was recorded: the next review counts the events after it (afterReview)
  helped?: BreakLever | 'unsure';
  cue?: 'present' | 'less' | 'gone';
}

export interface BreakPlan {
  id: Id;
  entryId: Id;                                  // the '−' entry
  identityId?: Id;
  statement?: { kind: 'iAm' | 'iAmNot'; text: string };
  cue: { precedingEntryId?: Id; feelings: BreakFeeling[]; people?: string };
  need?: BreakNeed;
  needNote?: string;                            // kept only with need === 'other'
  invisible: PlanTask[];                        // lever 'hide' (Khó thấy hơn)
  difficult: PlanTask[];                        // lever 'block' (Khó làm hơn)
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  replacementHabitId?: Id;
  events: PlanEvent[];                          // ascending by (date, at)
  reviews: PlanReview[];                        // ascending by on
  startDate: DateKey;
  status: 'active' | 'ended';
  reviewOn?: DateKey;                           // present iff status === 'active'
  slipCheckAckOn?: DateKey;                     // the latest slip when "Để sau" or a lever was chosen on the check
  endedAt?: ISODateTime;                        // present iff status === 'ended'
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

export const SCHEMA_VERSION = 2 as const;

// ScorecardEntry: the reserved `breakPlanId?: Id` is REMOVED.

// ---------- break plan draft (in memory only; never persisted or exported) ----------
export type BreakStep = 'cue' | 'levers' | 'review';
export interface BreakDraft {
  entryId: Id;
  identityId?: Id;                              // undefined = "Chưa rõ, để sau" (the default)
  precedingEntryId?: Id;
  feelings: BreakFeeling[];
  people?: string;
  need?: BreakNeed;
  needNote?: string;
  hide: string[];                               // task texts, in the order chosen
  block: string[];
  statementKind: 'iAm' | 'iAmNot';              // default 'iAmNot'
  statementText?: string;
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  startedAt: ISODateTime;
}

// HabitDraft gains: breakPlanId?: Id    (a replacement started from a plan)
// DraftInit (domain/draft.ts) gains: breakPlanId?: Id

// ---------- derived ----------
export interface TallyStroke { key: string; date: DateKey }   // VoteStroke stays and is assignable
export type PlanLine =
  | { kind: 'check' }
  | { kind: 'task'; lever: PlanTaskLever; task: PlanTask }
  | { kind: 'review' }
  | null;
export interface PlanRow {
  planId: Id;
  total: number;            // avoided events, all time
  today: number;            // avoided events today
  recent: number;           // avoided events in the last 28 days
  strokes: TallyStroke[];   // the same 28 days, chronological
  line: PlanLine;
}
// TimelineItem kind 'entry' gains: plan?: PlanRow   (present iff the entry has a live plan)
// CandidateReason gains: 'breakPlan'                 (bucket unavailable)
```

**Changes from the type reserved in v1, and why**

| Reserved v1 | v1.1 | Why |
|---|---|---|
| `ScorecardEntry.breakPlanId?: Id` | Removed. The live plan comes from `livePlanFor(data, entryId)` | One source of truth. A back-pointer would have to stay in sync through every create, end, archive and undo. With fewer than 200 entries, deriving it costs nothing |
| `invisible / difficult: OneTimeTask[]` | `PlanTask[]`, with no `lever` field | `OneTimeTask.lever` is `'obvious' \| 'easy'`, which are build-side laws and wrong for a plan. The array already says which lever a task belongs to |
| `cue.location`, `cue.timeMin` | Removed. They are shown from the entry itself | They copied entry fields and would go stale after an edit in Sửa ngày |
| `cue.feelings: string[]` | `BreakFeeling[]` codes | Stored as codes rather than Vietnamese text, so the copy can change. The validator rejects unknown codes |
| `need` union | Gains `'rest'` | Rest is the most common need behind scrolling in bed, watching on the sofa and snacking |
| `needNote` | Dropped unless `need === 'other'` | It was only ever meant for "Khác" |
| `events` | Same shape. Rules: at most 20 `avoided` per day, at most 1 `slip` per day, `cueNote` only on slips, kept sorted | The shape fits. The commands enforce the rules |
| `status: 'active' \| 'paused' \| 'ended'` | `'active' \| 'ended'` | Pause is out (§13.1) |
| none | `startDate` (required) | Day logic needs the logical start day, and `createdAt` is a timestamp |
| none | `reviews` (required, defaults to `[]`) | Reflection needs a record, and the next `reviewOn` follows from it |
| none | `slipCheckAckOn`, `endedAt` | `slipCheckAckOn` hides the check until the next slip. `endedAt` gives the end date shown on the ended sheet |
| `reviewOn`, `replacementHabitId`, `unattractive`, `unsatisfying`, `statement`, `identityId` | Unchanged | They fit |

**Schema version: bump to 2, with a trivial migration.** Every v1 document has `breakPlans: {}`, so no user data needs reshaping. The bump exists to protect older clients:

1. **Silent data loss in old tabs.** A v1.0 tab still open, or a v1.0 service worker not yet updated, would load a v1.1 document. Its validator drops unknown keys (`startDate`, `reviews`, …), so its next save would erase plan data.
2. **Old validator rejects plan tasks.** The v1.0 validator requires `lever ∈ {'obvious','easy'}` on tasks, so it would send the user to the recovery screen.

With `schemaVersion: 2`, both cases take the existing `SCHEMA_NEWER` path: an old tab shows the read-only screen, and an old app importing a v1.1 file shows "Bản sao lưu này được tạo bởi phiên bản mới hơn…". The `premigrate` snapshot is written automatically on first load, and the migrated document is stored one `rev` higher, so an old tab still holding it hears a higher rev, re-reads it and goes read-only. If a tab of the old build still saves a v1 document over a v2 one (a race), the v1.1 tab that adopts it keeps the plans it holds in memory, drops those whose entry is gone (`repairPlans` ends those on an archived entry), and stores the document back as v2 one rev higher. A demo stored by v1.0 is rebuilt, not migrated, so it has P1 and P2. A launch into the demo migrates the real document behind it, with its `premigrate` snapshot. `BackupFile.format` stays 1.

```ts
// migrations.ts: MIGRATIONS[0], v1 -> v2. Tolerant of shape: the validator rejects what is malformed.
(prev) => {
  const o = prev as Record<string, unknown>;
  const entries = isObj(o.entries)
    ? Object.fromEntries(Object.entries(o.entries).map(([k, e]) => {
        if (!isObj(e)) return [k, e];
        const { breakPlanId: _drop, ...rest } = e;
        return [k, rest];
      }))
    : o.entries;
  return { ...o, schemaVersion: 2, entries, breakPlans: {} };
}
```

**Validation updates** (`validation.ts`)

- **`breakPlan()` is rewritten for the final shape.**
  - `planTask` reads `id`, `text` and `createdAt`, plus `doneAt` when present.
  - `feelings` are `oneOf` the `BreakFeeling` codes, `need` is `oneOf` the `BreakNeed` codes, and `status` is `oneOf ['active','ended']`.
  - `reviews` defaults to `[]`. `startDate` and `slipCheckAckOn` must be `dateKey`s. A review's `at` is optional and must be an `isoTime` when present.
  - `events` and `reviews` are sorted, `cueNote` is dropped from avoided events, and `needNote` is dropped unless `need === 'other'`.
- **`entry()`** no longer reads `breakPlanId`. Unknown keys are dropped, as before.
- **`repairPlans(entries, plans, habits)`** is a new pass that runs after the records are read. It repairs and never fails, except for rule 1. This matches v1's tolerance of orphan habits.
  1. A plan whose `entryId` is unknown → INVALID_INPUT (`breakPlans.{id}.entryId`). This is the only hard failure.
  2. A live plan on an archived entry or a bookend → `status: 'ended'`, `endedAt = updatedAt`, and `reviewOn` is removed.
  3. Two or more live plans on one entry: the newest by `createdAt` stays live, and the others are ended as in rule 2.
  4. `ended` without `endedAt` → `endedAt = updatedAt`. `ended` with `reviewOn` → `reviewOn` is removed. `active` without `reviewOn` → `reviewOn = addDays(startDate, 7)`.
  5. An unknown `cue.precedingEntryId` or `identityId` is dropped. `replacementHabitId` is kept even when the habit is retired, because it is history.
- **Fixtures.** `emptyData`, `seed.ts` and `__fixtures__/builders.ts` move to `schemaVersion: 2`. A new `__fixtures__/v2.sample.json` holds one active plan and one ended plan.

---

### 13.4 Screens

The global rules from §4 apply:
- the 430px column;
- the 52px full-width Mực tím primary;
- a disabled primary that says what is missing;
- 44px targets;
- sentence case;
- focus moving to each step's `<h1>`.

Every screen reuses `src/ui` primitives:
- **Layout:** `Screen` (header, then `<h1>`, then `lead`), `StepHeader`, `PinnedFooter`, `RowButton`, `SectionHeading`, `Banner`.
- **Controls:** `Button`, `Field`, `TextInput` (with `prefix`), `Segmented`, `ChipRow`.
- **Overlays:** `Sheet`, `Dialog`.
- **Tally:** `Tally` (the ended plan's pile on B1); the row's avoid button is a plain button in `EntryRow`.

Color rule on plan surfaces:
- No `ui/Button` appears on a timeline plan row.
- Plan checkboxes on rows, B1, B2 and B3 use `accent-color: var(--color-ink)`, following the `ListPass` precedent.
- Sheets and full screens may use the normal secondary and text buttons.

#### T1a: entry sheet

| Entry state | Top of the sheet |
|---|---|
| '−', not a bookend, no live plan | Secondary `Bớt việc này`, then the Phụ Chì helper. **No** `+ Thêm thói quen sau việc này` at the top, because the bad act should not be the first cue offered. The anchor picker still lists the entry with its existing −2 score. If the latest plan has ended, the text button "Kế hoạch trước: đã tránh {n} lần" follows |
| Live plan (any rating) | "Đang bớt việc này. Đã tránh {n} lần." with secondary `Xem kế hoạch bớt`. No `+ Thêm thói quen sau việc này`, because the entry is not an anchor while it has a plan |
| Any other entry | v1 unchanged (`+ Thêm thói quen sau việc này` or the rate-first fallback). If the latest plan has ended, the text button "Kế hoạch trước: đã tránh {n} lần" follows |

```
┌──────────────────────────────────────────────┐
│ ───                                          │
│ Lướt điện thoại trên giường                  │  Tiêu đề 22/30
│ [             Bớt việc này                ]  │  secondary
│ Không cần bỏ ngay. Nếp giúp bạn đổi vài thứ  │  Phụ, Chì
│ quanh việc này để nó khó xảy ra hơn.         │
│                                              │
│ Tên việc  [ Lướt điện thoại trên giường   ]  │  fields as in v1
│ …                                            │
└──────────────────────────────────────────────┘
```

**Deleting with a live plan.** `Xóa việc này` runs the v1 flow unchanged, including the dependents dialog when it applies. The toast is "Đã xóa “{label}”. Kế hoạch bớt việc này cũng đã kết thúc." with `Hoàn tác`.

#### B0 Chọn việc muốn bớt (`#/break/pick`, full screen)

- **Header.** `Screen` with `StepHeader` `‹ Quay lại`. It goes back in history, and on a deep link it goes to `/about/bot`.
- **Title and lead.** Title "Chọn việc muốn bớt". Lead "Đây là những việc bạn đã đánh giá là đi ngược. Chọn một việc để lập kế hoạch bớt."
- **Rows.** One `RowButton` (48px or taller) per non-bookend '−' entry, in day order.
  - The row shows the label and the sub "{06:32}, ở {phòng ngủ}"; missing parts are left out.
  - With a live plan, the sub is "Đang bớt, đã tránh {n} lần" and the row pushes `/break/:id`.
  - Otherwise the row calls `useStartBreak(entryId)`, so B0 is the wizard's base.
- **Empty state.** "Chưa có việc nào được đánh giá là đi ngược. Bạn có thể đánh giá lại ngày của mình." with secondary `Đánh giá lại` → `/edit-day/rate`.

#### BW plan wizard frame (`#/break/new/:entryId/:step`)

- **Layout.** Full screen. `StepHeader` holds `‹ Quay lại`, the progress bar "Bước {i} trên 3" and `Đóng`. The `<h1>` comes next, then the `lead` "Bớt: {label}" (Phụ, Chì) on the cue and levers steps. The review step has no lead because its title names the entry.
- **Footer.** The primary sits in the `PinnedFooter`.
- **Interruptions.** None.

**BW-cue**

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại     ▬▬▬▬▬▬▬▬···················  Đóng │  Bước 1 trên 3
│ Điều gì xảy ra ngay trước đó?                │  Câu hỏi 28/38
│ Bớt: Lướt điện thoại trên giường             │  lead, Phụ, Chì
│ Thói quen thường bắt đầu từ một tín hiệu.    │  Phụ
│ Thấy rõ tín hiệu thì dễ đổi hơn.             │
│                                              │
│ Ngay trước: Chuông báo thức reo, 06:30,      │  Thân
│ ở phòng ngủ                             Đổi  │  text button
│                                              │
│ Lúc đó bạn thường cảm thấy thế nào?          │  Mục
│ (Mệt)(Chán)(Căng thẳng)(Lo lắng)(Cô đơn)     │  ChipRow, multi-select, wrapping (2 lines, then +n)
│                                              │
│ Việc này đang đáp ứng nhu cầu gì?            │  Mục
│ (Giảm căng thẳng)(Nghỉ cho đỡ mệt)(+n)       │  ChipRow, single-select, wrapping
│                                              │
│ Thêm người thường ở cạnh lúc đó (không bắt   │  text button
│ buộc)                                        │
├──────────────────────────────────────────────┤
│ [                  Tiếp                    ] │
└──────────────────────────────────────────────┘
```

- **Prefill.** `precedingEntryId = precedingEntry(data, entryId)?.id`. The line reads "Ngay trước: {planCueLine}", where `planCueLine` is "{label}, {HH:mm}, ở {place}" with missing parts left out. When there is no earlier entry, the line and `Đổi` are hidden.
- **`Đổi`** expands a radio list headed "Việc ngay trước đó". It holds every active entry earlier than the '−' entry, nearest first, with the current one selected. Choosing one by tap, or by Enter or Space, collapses the list and returns focus to `Đổi`. Arrow keys only move the selection, which is saved, and the list stays open (WCAG 3.2.2).
- **Feelings** are toggle chips (`aria-pressed`): Mệt, Chán, Căng thẳng, Lo lắng, Cô đơn, Bình thường.
- **Need** is single-select (`aria-pressed`; tapping again clears it): Giảm căng thẳng, Nghỉ cho đỡ mệt, Giải trí, Kết nối, Tránh việc khó, Khác. `Khác` reveals the field "Nhu cầu đó là gì?" with placeholder "Ví dụ: cho có việc trong tay".
- **The people link** reveals the field "Ai thường ở cạnh bạn lúc đó?" with placeholder "Ví dụ: một mình, đồng nghiệp".
- **Primary.** `Tiếp` is always enabled.

**BW-levers**

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại     ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬····  Đóng │  Bước 2 trên 3
│ Làm cho việc này khó xảy ra hơn              │  28/38
│ Bớt: Lướt điện thoại trên giường             │  lead
│ Chọn ít nhất một thay đổi làm một lần rồi để │  Phụ
│ đó. Đổi chỗ để đồ thường dễ hơn cố nhịn mỗi  │
│ ngày.                                        │
│                                              │
│ Khó thấy hơn                                 │  Mục
│ Làm sao để không nhìn thấy tín hiệu?         │  Phụ
│ [✓] Chuyển cục sạc ra khỏi phòng ngủ         │  44px checkbox rows
│ [ ] Đặt một đồng hồ báo thức riêng cạnh      │
│     giường                                   │
│ [ ] Gỡ app khỏi màn hình chính               │
│ Viết cách khác                               │  text button → input + Thêm
│                                              │
│ Khó làm hơn                                  │  Mục
│ Làm sao để việc này mất công hơn?            │
│ [ ] Đăng xuất mạng xã hội, không lưu mật     │
│     khẩu                                     │
│ [ ] Hẹn giờ tắt wifi lúc 23:00               │
│ [ ] Bật giới hạn thời gian cho app           │
│ Viết cách khác                               │
│ Một quyết định làm một lần, có tác dụng lâu  │  Phụ
│ dài.                                         │
│ Vì sao làm ngược bốn đòn bẩy?                │  text button → #/about/bot
├──────────────────────────────────────────────┤
│ [                  Tiếp                    ] │
└──────────────────────────────────────────────┘
```

- **Suggestions.** Under each lever, suggestions come from `planTopic(label)` mapped through `vi.breakPlan.suggest`. They are vertical 44px checkbox rows, all visible. Ticking a row adds its text to `draft.hide` or `draft.block`, and unticking removes it.
- **"Viết cách khác"** opens a `TextInput` with `Thêm`. Placeholders: "Ví dụ: cất điều khiển TV vào ngăn kéo" for hide, "Ví dụ: đăng xuất tài khoản xem phim trên TV" for block. Enter or `Thêm` adds the text as a new ticked row in the same list. Duplicates (`sameText` across both lists) are ignored.
  - While the typed text matches `looksRecurring`, a non-blocking Phụ note sits under the input: "Việc này nghe như phải nhớ làm mỗi lần. Thử một thay đổi làm một lần rồi để đó, ví dụ: chuyển cục sạc ra khỏi phòng ngủ."
- **Primary `Tiếp`.** It first adds any non-empty text in an open input, deduplicated, then validates. When nothing is ticked, the missing message is "Chọn hoặc viết ít nhất một việc."
- **"Vì sao làm ngược bốn đòn bẩy?"** also adds that typed text before it opens `#/about/bot`. On the way back, the text is a ticked row of its own.

**BW-review**

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại     ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬  Đóng │  Bước 3 trên 3
│ Kế hoạch bớt: Lướt điện thoại trên giường    │  28/38
│ ┌──────────────────────────────────────────┐ │  1px Chì 30%, radius 8
│ │ Tín hiệu: Chuông báo thức reo, 06:30, ở  │ │  Thân
│ │ phòng ngủ                                │ │
│ │ Việc làm một lần                         │ │  Mục
│ │ • Chuyển cục sạc ra khỏi phòng ngủ       │ │
│ └──────────────────────────────────────────┘ │
│ Từ hôm nay, mỗi lần vừa tránh được, chạm     │  Phụ
│ “Vừa tránh được” dưới việc này ở mục Ngày.   │
│                                              │
│ Bớt việc này giúp bạn trở thành ai?          │  Mục, when ≥1 identity
│ (•) Chưa rõ, để sau                          │  radios
│ ( ) Tôi là người giữ sức khỏe                │
│                                              │
│ Câu cho phiên bản mới của bạn (không bắt     │  Mục
│ buộc)                                        │
│ [Tôi không phải người | Tôi là người]        │  Segmented
│ [Tôi không phải người│lướt điện thoại trên…] │  TextInput with prefix
│                                              │
│ Thêm cho chắc (không bắt buộc)            ▾  │  collapsed disclosure
│                                              │
│ Bạn đang bớt “Xem YouTube trên sofa”. Bớt    │  pacing note, Chì,
│ từng việc một thường dễ giữ hơn.             │  only with another live plan
├──────────────────────────────────────────────┤
│ [               Bắt đầu bớt                ] │
│ Quay lại sửa                                 │  text button → levers
└──────────────────────────────────────────────┘
```

- **Identity.** Shown only when there is at least one active identity. One radio per active identity reads "Tôi là người {statement}", plus "Chưa rõ, để sau", which is the default. Nothing is guessed. Hint (Phụ): "Mỗi lần tránh được là thêm một lần bạn sống như người này."
- **Statement.** A `Segmented` with `Tôi không phải người | Tôi là người` (default `Tôi không phải người`), then a `TextInput` whose `prefix` is the chosen kind.
  - The placeholder for iAmNot is `lowerFirst(entry.label)`. The placeholder for iAm is "để điện thoại ngoài phòng ngủ".
  - An empty text means no statement.
  - A typed prefix ("Tôi là người …" or "Tôi không phải người …", any case) is removed, together with the sentence's own full stop. When text remains, the typed prefix's kind replaces the segment's: in BW when the plan is created, in B2 when the text is saved on blur (the segment then follows).
- **The disclosure** "Thêm cho chắc (không bắt buộc)" expands to the sub "Điền điều nào bạn nghĩ ra ngay, còn lại để sau." and four fields, in order:
  1. **Kém hấp dẫn hơn.** "Không làm việc này, ngay lúc đó bạn được gì?", placeholder "Dậy nhẹ đầu, có thời gian uống cốc nước".
  2. "Câu để nói thành tiếng khi sắp làm", placeholder "Mình sắp … Việc này sẽ khiến …". Hint: "Đọc to câu này khi tay bắt đầu làm theo thói quen."
  3. **Kém thỏa mãn hơn.** "Ai sẽ cùng bạn giữ cam kết?", placeholder "Tên một người bạn tin".
  4. "Nếu không giữ được, tôi sẽ …", placeholder "rửa bát cả tuần". Note: "Sau khi bắt đầu, bạn có thể tạo thẻ cam kết để gửi cho người đó."
- **Primary `Bắt đầu bớt`.**
  - It is guarded by the `leaving` ref, so a double tap commits once.
  - It runs `createBreakPlan`, then lands on Ngày as described in §13.2, with the toast `review.started(entry.label)`: "Đã bắt đầu bớt “{label}”. Mỗi lần vừa tránh được, chạm “Vừa tránh được” dưới dòng đó."
  - On a DomainError: the toast "Chưa lưu được kế hoạch. Hãy thử lại." The draft is kept, and the `leaving` ref is reset.

#### T1 row: the avoid button (geometry in §13.5)

```
│ 06:30 ●  Chuông báo thức reo                 │
│ 06:32 ●  Lướt điện thoại trên giường         │
│       │  ┃ Đang bớt, đã tránh 12 lần          │  card with a Chì edge; Phụ, Chì
│       │  ┃ ( ⛨ Vừa tránh được )               │  Mực pill, 44px
│       │  ┃ Làm một lần: đăng xuất mạng xã hội,│  Line Q (check / task / review)
│       │  ┃ không lưu mật khẩu                 │
│ 06:50 ●  Đánh răng                           │
```

**The avoid button** (2026-10-24: a Chì square with a "+" in the rating column did not say what it was for)
- "Vừa tránh được" with a 16px shield icon: a Mực outlined pill, 32px visible (Phụ 600) inside a 44px hit area, on the row's card under the label (2026-10-24: at 44px it outweighed the rows around it). It has a single state that never changes during the day, which avoids a "done today" look.
- **On tap.**
  - Haptic `tap()` and the `check` sound (§9 "Sound").
  - The line over it, "Đang bớt, đã tránh {n} lần", counts one more.
  - A toast with `Hoàn tác` appears: "Đã ghi thêm một lần tránh được. Tổng cộng {n} lần." When the plan's `identityId` names an active identity, the toast is "Đã ghi thêm một lần tránh được, đúng như người {statement} sẽ làm. Tổng cộng {n} lần." (`avoidLoggedLine`, which drops trailing punctuation the statement was saved with, so "đọc sách." never gives ".."). This text is plain, with no tally and no vote.
- **At the daily cap** (20): the toast "Mỗi ngày ghi được tối đa 20 lần." and nothing is written.
- **Unscheduled days.** On days the entry is not scheduled (label in Chì), the button still shows and still logs.

#### B1 plan sheet (`#/break/:id`)

The sheet is grouped like T1b (2026-10-24: everything laid out at once read as a pile). An active plan's main page holds only today; four items each open a page of the same sheet, `#/break/:id/{tien-do|cach-bot|thay-the|chinh}`. Each page has the sheet title above its own as the way back (`Quay lại Bớt: {label}`); that button, Esc, the scrim and the system back all return to the main page, where focus goes back to the item that opened the page. A new page starts at the top with focus on its title. An ended plan has no pages.

```
Main page                                     Cách bớt
┌────────────────────────────────────┐        ┌────────────────────────────────────┐
│ ───                                │        │ ‹ Bớt: Xem YouTube trên sofa       │
│ Bớt: Xem YouTube trên sofa         │ Tiêu đề│ Cách bớt                           │
│ Ngay trước: Ăn tối, 19:00, ở bàn ăn│ Phụ    │ ┌╌ Khó thấy hơn ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ • ┐ │ dashed, yellow dot
│ ┌ Kế hoạch này cần chỉnh một chút ┐│ check  │ ╎ Cất bớt thứ gợi ra việc này     ╎ │
│ │ …                               ││ (due)  │ ╎ + Thêm cách                     ╎ │
│ └─────────────────────────────────┘│        │ └╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌┘ │
│ ┌ Hôm nay ───────────────────────┐ │ card   │ ┌ Khó làm hơn ───────────────── ✓ ┐ │ card, check
│ │ [ ⛨      Vừa tránh được      ] │ │        │ │ Làm cho việc này mất công hơn   │ │
│ │          Hôm nay lỡ làm        │ │        │ │ [ ] Tắt tự động phát tập tiếp…  │ │
│ └────────────────────────────────┘ │        │ │ Sửa                             │ │
│ [▦] Tiến độ                      › │        │ └─────────────────────────────────┘ │
│     Đã tránh 2 lần                 │        │ …                                  │
│ [◌] Cách bớt                 (2) › │        │ Tạo thẻ cam kết                    │
│     Thêm cách giúp bớt dễ hơn      │        │ Vì sao những cách này giúp bớt được?│
│ [⇄] Thói quen thay thế           › │        └────────────────────────────────────┘
│     Chưa có                        │
│ [≡] Chỉnh kế hoạch               › │
│     Lý do, người bạn muốn thành, … │
└────────────────────────────────────┘
```

**Main page**
- The title is "Bớt: {label}", with the cue under it in Phụ: "Ngay trước: {planCueLine(cueEntry)}", read from the entries so it follows edits and moves. The statement and the sentence to say are not on this page: they sit on Chỉnh kế hoạch and Cách bớt.
- **Due block.** The check block shows when `slipCheckDue`. Otherwise the review block shows when `reviewDue`.
  - **Check block**, in order:
    1. Title "Kế hoạch này cần chỉnh một chút" and the sub "Hai lần gần đây đều lỡ làm. Thường là do một cách bớt còn yếu, không phải do bạn."
    2. When any task has no `doneAt`: "Trong kế hoạch còn những việc chưa làm:" followed by those tasks as checkboxes (`completePlanTask`).
    3. When slips in the run have notes: "Lúc lỡ: {note1}; {note2}." in Phụ, Chì (`slipNotesLine`, which drops each note's own trailing punctuation).
    4. "Chọn một cách bớt để chỉnh:" and four secondary small buttons in law order, laid out 2×2 (`LeverButtons`). Each button shows the lever name and, under it in Phụ Chì, what its edit screen holds (`leverHints`: "Cất bớt thứ gợi ra việc này", "Nghĩ tới cái được khi không làm", "Làm cho việc này mất công hơn", "Có người cùng giữ cam kết"). The name alone is the button's accessible name, and the line is its description. Each calls `ackSlipCheck`, then pushes `/break/:id/edit/{hide|attract|block|contract}`.
    5. When there is no live replacement: the text button "Hoặc thêm một thói quen thay thế" (`useStartReplacement`). The habit created there answers the check (`createHabitFromDraft` acks it). Backing out of the wizard leaves the check up.
    6. `Để sau`, which calls `ackSlipCheck`.
  - **Review block.** "Đến lúc nhìn lại kế hoạch này" with secondary `Nhìn lại` → `/break/:id/reflect`, and the text button `Để sau`. `Để sau` runs `snoozePlanReview` and shows the toast "Đã dời lần nhìn lại sang tuần sau."
  - A due block that goes away takes the pressed button with it: focus waits on the Hôm nay heading.
- **Hôm nay**, the one card with the day's own buttons.
  - A full-width primary `Vừa tránh được` with a shield icon, the same command and the same name as the row (2026-11-06: it read `Đã tránh được`, a second name for one action).
  - When n > 0: "Hôm nay đã tránh {n} lần." with the text button `Ghi nhầm, bỏ 1 lần`. That runs `unlogAvoided` and shows the toast "Đã bỏ 1 lần ghi nhầm."
  - The text button `Hôm nay lỡ làm`, centred under it. Once a slip is logged today, it is replaced by "Hôm nay đã ghi một lần lỡ làm.", then "Lúc đó: {note}" (when there is a note), then `Sửa ghi chú` and `Ghi nhầm, bỏ đi`. `Ghi nhầm, bỏ đi` runs `clearSlip` and shows the toast "Đã bỏ lần lỡ làm ghi nhầm." with `Hoàn tác`.
- The four items are links (`aria-label` = the name, the status line as `aria-describedby`), as on T1b:

| Item | Status line |
|---|---|
| Tiến độ | "Đã tránh {n} lần", or "Chưa tránh lần nào" |
| Cách bớt | "Thêm cách giúp bớt dễ hơn" while a lever is unused; then "Còn {k} việc chuẩn bị" while tasks are open, else "Đang dùng đủ 4 cách". A lever is in use when it has a task, a reframe or sentence to say, or half a contract. The yellow number counts the unused levers, read as "Còn {n} cách chưa dùng", with T1b's bump |
| Thói quen thay thế | The replacement habit's current level, or "Chưa có" |
| Chỉnh kế hoạch | "Lý do, người bạn muốn thành, kết thúc" |

- The sheet never says "phiếu", "chuỗi" or "streak".

**Tiến độ**
- One number: `avoidedTotal`, every avoidance since the start, over "lần đã tránh". It stays Mực: an avoidance is not a built thing, so never Mực tím. A slip never takes one away.
- "Tránh được ngay sau một lần lỡ làm: {n} lần", hidden when n is 0.

**Cách bớt**
- Four cards in law order. Each card shows the lever name (Thân 600) over its `leverHints` line in Phụ Chì. A lever in use is a filled card with a check; an unused one is a dashed outline with a yellow dot.
- Under the content, `Sửa`, or `+ Thêm cách` when unused, each described by the lever name, opens `/break/:id/edit/{part}`.
  - **Khó thấy hơn** and **Khó làm hơn** list their tasks as 48px Mực checkboxes. Ticking runs `completePlanTask`, strikes the task through and shows "Đã xong. Từ giờ “{label}” sẽ khó xảy ra hơn." right under it (a `role="status"` line), with no toast. Unticking runs `uncompletePlanTask`.
  - **Kém hấp dẫn hơn** shows the reframe, then "Nói thành tiếng: “{pointAndCall}”" in Phụ.
  - **Kém thỏa mãn hơn** shows the contract row: "{partner} cùng giữ cam kết. Nếu không giữ được: {consequence}", or one of its two halves when only one is set. The partner appears nowhere else on the sheet.
- `Tạo thẻ cam kết` appears when the partner or the consequence is set. The link "Vì sao những cách này giúp bớt được?" (`#/about/bot`) closes the page.

**Thói quen thay thế**
- When `replacementHabitId` names a non-retired habit: a `RowButton` with that habit's `planSentence` and the sub "Số lần đã làm: {n}" (`totalReps`), opening `/habit/:id`.
- Otherwise, when `replacementAnchor` resolves: "Bạn có muốn thêm một thói quen tốt đáp ứng cùng nhu cầu, gắn sau “{anchor label}”?" with secondary `Thêm thói quen thay thế`.
- With no anchor at all: "Trong ngày chưa có việc nào trước việc này để gắn thói quen thay thế." and no button.

**Chỉnh kế hoạch**: full-width rows as on T1b, each named by its action with one line in Chì (its description), and `Kết thúc kế hoạch` apart below in `--color-danger`.

| Row | Line | Does |
|---|---|---|
| `Điều gì dẫn tới việc này` | The first loop row, or "Chưa ghi". The other rows follow under the button in Phụ | `/break/:id/edit/cue` |
| `Người bạn đang trở thành` | The plan's statement ("Tôi không phải người …."), else "Tôi là người {identity}" for a linked active identity, else "Chưa chọn" | `/break/:id/edit/who` |
| `Sửa việc này` | Tên, giờ, đánh giá | `/entry/:entryId`, or back to the entry sheet when B1 was opened from it (§13.2) |
| `Kết thúc kế hoạch` | Số lần đã tránh vẫn được giữ | The end dialog. After `Kết thúc`, the sheet goes back to the main page, now the ended plan, with focus on "Đã kết thúc ngày …" |

- Loop rows: "Ngay trước: {planCueLine(cueEntry)}", "Cảm giác lúc đó: {feelings lowercased, joined with ', '}", "Nhu cầu: {need lowercased, or needNote}", "Ai ở cạnh: {people}". Missing rows are left out, and so is the need row when the need is 'other' with no note.

**Ended plan (read-only)**, one page with no items:
- Title "Kế hoạch đã kết thúc: {label}", then the statement when set.
- "Đã kết thúc ngày {dd/MM/yyyy}. Đã tránh {n} lần." Focus goes here after ending and after the dependents block is answered.
- **Những lần đã tránh.**
  - `Tally` `ink="pencil"` `size="block"` over the last 84 days, labelled "Đã tránh {n} lần, {w} lần trong 12 tuần gần đây".
  - "Tổng cộng {n} lần", then the recoveries line, hidden at 0.
  - When the total is 0: "Chưa có lần nào. Mỗi lần tránh được là một nét ở đây."
- Cách bớt, only the levers the plan had, and "Điều gì dẫn tới việc này" with who the user was becoming, as plain text with no controls. The sentence to say sits in Kém hấp dẫn hơn, once.
- `Đánh giá lại việc này` → `/entry/:entryId` (or back to the entry sheet when B1 was opened from it, §13.2), and also `Bắt đầu kế hoạch mới` when `canStartPlan` is ok.
- **Dependents block**, shown once, right after `Kết thúc` in this session (`uiStore.justEndedPlanId`). It appears only when the entry anchors non-retired habits and `anchorAbove(data, entryId)` resolves.
  - Copy for one habit: "“{twoMinute}” đang gắn sau việc này. Khi việc này ít xảy ra, thói quen đó dễ bị quên. Chuyển sang gắn sau “{target}”?"
  - Copy for several: "Có {n} thói quen đang gắn sau việc này. Khi việc này ít xảy ra, các thói quen đó dễ bị quên. Chuyển sang gắn sau “{target}”?"
  - `Chuyển` runs `moveChildren` and shows the toast "Đã chuyển {n} thói quen sang sau “{target}”." with `Hoàn tác`. `Giữ nguyên` hides the block.

**Dialogs**
- **End.** Title "Kết thúc kế hoạch bớt “{label}”?", body "Số lần đã tránh vẫn được giữ. Cứ để nguyên những thay đổi đã làm quanh việc này, vì tín hiệu cũ có thể quay lại. Việc này vẫn ở trong ngày của bạn để bạn đánh giá lại khi muốn.", buttons `Kết thúc` and `Giữ lại`. After `Kết thúc`: the toast "Đã kết thúc kế hoạch." with `Hoàn tác`, and the sheet switches to ended mode.
- **Slip** (after `Hôm nay lỡ làm`).
  - `logSlip` runs first, then the Dialog opens with `initialFocus` on its title, so the keyboard does not open. The dialog is bound to the date of the slip it opened for: the slip just logged, or today's slip for `Sửa ghi chú`.
  - Title "Đã ghi. Tín hiệu lúc đó là gì?", body "Số lần đã tránh vẫn giữ nguyên. Một lần lỡ là chuyện bình thường."
  - A `TextInput` with placeholder "Ví dụ: vừa tắt báo thức, còn nằm trên giường".
  - Under it, a `ChipRow` labelled "Gợi ý" with the plan's feelings, or all six when none were chosen. A tap fills an empty input with the chip, or appends ", {chip}" to a non-empty one after dropping that note's trailing punctuation (`noteWithChip`). The chip is lowercased either way, because the note is spliced mid-sentence. The input has `autoCapitalize="none"`, like the other spliced plan fields.
  - When the sentence to say out loud is set, it appears in Phụ: "Lần tới, thử nói: “{pointAndCall}”".
  - Buttons: `Lưu` (runs `logSlip` with `cueNote` and the `date` of the slip the dialog opened for) and `Bỏ qua`.
  - `Sửa ghi chú` opens the same dialog with the title "Tín hiệu lúc đó là gì?".

#### B2 edit one part (`#/break/:id/edit/:part`)

- **Frame.** Full screen, with `StepHeader` `‹ Quay lại` and a `PinnedFooter` primary `Xong` that goes back.
- **Saving.** Fields save on blur (`CommitFields`). Adding, removing and ticking a task save immediately.

| Part | Title | Content |
|---|---|---|
| `who` | Người bạn đang trở thành | The identity radios from BW-review (when any active identity exists), then the statement `Segmented` and prefixed input |
| `cue` | Tín hiệu và nhu cầu | The BW-cue form |
| `hide` | Khó thấy hơn | Prompt "Làm sao để không nhìn thấy tín hiệu?", the plan's tasks as checkboxes (ticked means done; undone ones with `Bỏ`), then the unchosen suggestions under the label "Gợi ý" as 44px add buttons (a plus icon and the text, accessible name "Thêm: {text}"; a tap adds it as an undone task), and "Viết cách khác". In B2 a checkbox only ever means done |
| `block` | Khó làm hơn | The same layout with "Làm sao để việc này mất công hơn?" and the note "Một quyết định làm một lần, có tác dụng lâu dài." |
| `attract` | Kém hấp dẫn hơn | The reframe field, and the sentence to say out loud with its hint |
| `contract` | Kém thỏa mãn hơn | The partner and consequence fields, then `Tạo thẻ cam kết` (when either is set) → `/break/:id/contract` |

- **`Bỏ`** has the accessible name "Bỏ: {text}".
- **Focus.** `Bỏ` and a suggestion's add button take themselves away. Focus moves to the item now in their place in the same list, or the last item when they were at the end. For a task row, it then falls back to the first suggestion, then to "Viết cách khác". After an add, focus never lands on the new task's checkbox.
- **Last task.** When the plan has only one task left across both lists, `Bỏ` shows the inline line "Kế hoạch cần ít nhất một việc làm một lần." and nothing is removed.

#### B3 Nhìn lại (`#/break/:id/reflect`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ Một tuần với kế hoạch này                    │  28/38
│ Từ khi bắt đầu: đã tránh 14 lần.             │  Thân
│                                              │
│ Bạn đã làm xong việc nào?                    │  Mục
│ [✓] Chuyển cục sạc ra khỏi phòng ngủ         │  live checkboxes, ink
│ [✓] Đăng xuất mạng xã hội, không lưu mật khẩu│
│                                              │
│ Cách nào giúp nhất?                          │  radiogroup
│ ( ) Khó thấy hơn                             │  only levers the plan uses
│ ( ) Khó làm hơn                              │
│ ( ) Chưa rõ                                  │
│                                              │
│ Tín hiệu còn đó không?                       │  radiogroup
│ ( ) Vẫn còn như cũ                           │
│ ( ) Đã ít hơn                                │
│ ( ) Gần như không còn                        │
│ Lúc lỡ: vừa tắt báo thức.                    │  Phụ, when notes exist
│                                              │
│ Muốn chỉnh phần nào?                         │  Mục
│ [ Khó thấy hơn ] [ Kém hấp dẫn hơn ]         │  secondary sm, 2×2
│ [ Khó làm hơn  ] [ Kém thỏa mãn hơn ]        │
│                                              │
│ Chưa có thói quen thay thế. Một thói quen    │  Phụ, when none
│ tốt đáp ứng cùng nhu cầu thường giúp bớt dễ  │
│ hơn.                                         │
│ Thêm thói quen thay thế                      │  text button
├──────────────────────────────────────────────┤
│ [           Giữ nguyên kế hoạch            ] │  primary, fixed
└──────────────────────────────────────────────┘
```

- **Title.** "Một tuần với kế hoạch này" when `reviews` is empty, else "Nhìn lại kế hoạch này".
- **Count line.** "Từ khi bắt đầu: đã tránh {n} lần." or "Từ lần nhìn lại trước: đã tránh {n} lần." (`avoidedBetween` from the last review, so `afterReview` applies). Slips are not counted.
- **Levers asked about.** `Cách nào giúp nhất?` lists only the levers the plan uses, plus "Chưa rõ":
  - `hide` when `invisible` is non-empty;
  - `block` when `difficult` is non-empty;
  - `attract` when any `unattractive` text is set;
  - `contract` when any `unsatisfying` text is set.
- **Slip notes.** Notes on slips since the last review (`afterReview`) or since the start appear under the cue question as "Lúc lỡ: {notes joined with '; '}." (`slipNotesLine`).
- **"Gần như không còn"** adds the Phụ line "Nếu việc này không còn kéo bạn nữa, bạn có thể kết thúc kế hoạch và đánh giá lại nó. Những thay đổi đã làm thì cứ để nguyên." and the text button `Kết thúc kế hoạch`, which runs `recordPlanReview` and then opens the end dialog on B1.
- **Lever buttons.** The same `LeverButtons` as the B1 check block, each with its `leverHints` line as its description. The "Cách nào giúp nhất?" radios keep the names only. Each one sets `leaving`, runs `recordPlanReview` with the answers given so far, then replaces the route with `/break/:id/edit/{part}`.
- **Primary.** `Giữ nguyên kế hoạch` is fixed and never swaps. It runs `recordPlanReview`, shows the toast "Đã lưu lần nhìn lại. Lần tới sau 4 tuần.", and goes back.
- **Answers.** All answers are optional.
- **Thêm thói quen thay thế** (when there is no live replacement) is not a way out and records nothing, so the review stays due. Before `useStartReplacement`, the answers so far are written into B3's own history entry (`reflectAnswers`, through a replace). Backing out of the habit wizard therefore returns to B3 with its answers, and a habit created there leaves the review due on the row.

#### B4 Thẻ cam kết (`#/break/:id/contract`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ Thẻ cam kết                                  │  28/38
│ ┌──────────────────────────────────────────┐ │  1px Chì 30%, radius 8, Trang
│ │ Thẻ cam kết                              │ │  Mục
│ │ Tôi không phải người xem YouTube trên    │ │  Câu nối
│ │ sofa.                                    │ │
│ │ Từ Thứ Bảy, 17 tháng 10, tôi bớt “Xem    │ │  Thân
│ │ YouTube trên sofa”.                      │ │
│ │ Cách của tôi: tắt tự động phát tập tiếp  │ │
│ │ theo.                                    │ │
│ │ Nếu không giữ được, tôi sẽ rửa bát cả    │ │
│ │ tuần.                                    │ │
│ │ Người cùng giữ cam kết: Lan.             │ │
│ │ Ký tên: ________   Lan ký: ________      │ │
│ └──────────────────────────────────────────┘ │
│ Nếp không tự gửi gì cho ai. Bạn chọn người   │  Phụ, Chì
│ nhận trong bảng chia sẻ của máy.             │
├──────────────────────────────────────────────┤
│ [                 Chia sẻ                  ] │
│ Sửa                                          │  → edit/contract
└──────────────────────────────────────────────┘
```

- **Text.** The card text comes from `contractText` (§13.7) and is selectable (`user-select: text`).
- **Sharing.** `Chia sẻ` calls `platform.shareText('Thẻ cam kết', text)`:
  - `'shared'` or `'cancelled'`: nothing more happens.
  - `'copied'`: the toast "Đã chép nội dung thẻ. Dán vào tin nhắn để gửi."
  - `'unavailable'`: the inline line "Máy này chưa chia sẻ được. Hãy chọn và chép đoạn trên."
- **`Sửa`** opens `/break/:id/edit/contract`. Clearing both fields there leaves no card, so `Xong`, the header back or the system back from B2 lands in one step where B4 was opened from (B1's Cách bớt page, or B1 after a deep link), also when the last cleared field still has focus.

#### Replacement-habit hand-off (existing wizard)

- **Start.** `useStartReplacement(planId)` calls `useStartHabit()` with `{ anchor: replacementAnchor(data, plan), breakPlanId: plan.id, identity: plan.identityId ? { existingId: plan.identityId } : undefined }`. v1's guards and pending-draft dialog apply unchanged. It is reached from `Thêm thói quen thay thế` on B1 and B3, and from "Hoặc thêm một thói quen thay thế" in the check block.
- **The anchor** is never the '−' entry. The anchor step shows it collapsed as "Gắn sau: …".
- **W-behavior.** When `draft.breakPlanId` is set, it adds a Phụ line above the input: "Thay cho “{label}”, cùng đáp ứng nhu cầu: {need lowercased}." (with no need: "Thay cho “{label}”."). It also adds a `ChipRow` labelled "Gợi ý" with `replacementChips(plan)` (§13.6). A tap fills the input. No chip row appears when the list is empty.
- **W-review** adds the Phụ line "Thói quen này thay cho “{label}”." under the card.
- **`Bắt đầu`.** `createHabitFromDraft` also writes `plan.replacementHabitId`, and acks the plan's two-slips check when it is due. The insertion moment on `/` plays as in v1.

---

### 13.5 Timeline integration (T1 geometry at 390px)

**Rows.** An entry item that carries `plan` (live plans only) renders `EntryRow` in plan mode. Ended plans leave a plain entry row.

| Element | Position and style |
|---|---|
| Time, spine, mark | As on a plain row: time x16–60, spine x80, the entry's icon badge or 10px Chì node (hollow, or a dashed ring, when not scheduled today), centred on the label's y24. The time shows in left-handed mode too: nothing takes its column |
| Label | x102–374, Thân 16/24 500, Mực (Chì when not scheduled today), at most 2 lines. The label hit area opens `/break/:id` |
| Rating glyph | Not drawn, as on every row. The rating stays in the accessible name |
| Card | From x102 to the right edge, `--color-card`, `--radius-md`, a 3px Chì left edge, 8px 12px 4px padding. It holds, in order: the status line, the avoid button, Line Q |
| Status line | Phụ, Chì: "Đang bớt, đã tránh {n} lần" (`avoidedTotal`, which a slip never lowers), or "Đang bớt, chưa tránh lần nào" |
| Avoid button | "Vừa tránh được" with the 16px shield icon, a Mực outlined pill, 32px visible in a 44px hit area, inside `[data-avoid-slot]` (focus after a start or a task tick finds it there) |
| Line Q | Phụ 14/20, `--color-ink`, a plain `<button>` with class `planLine` (a 1px `--color-pencil` underline and a 44px minimum height), never a `ui/Button`. From `plan.line`: `check` shows "Hai lần gần đây đều lỡ làm. Mở để chỉnh kế hoạch." and opens `/break/:id`. `task` is a 44px checkbox row "Làm một lần: {lowerFirst(text)}" with `accent-color: var(--color-ink)` that runs `completePlanTask`, and it may wrap to 2 lines. `review` shows "Đến lúc nhìn lại kế hoạch này" and opens `/break/:id/reflect` |

**Hollow strokes** (the pile of an ended plan on B1)
- **`--tally-surface`.** §9 adds `--tally-surface: var(--color-paper)` on `:root`, and `Overlay.module.css` sets `--tally-surface: var(--color-sheet)` on `.sheet` and `.confirm`.
- **Rendering.** `ink="pencil"` renders two `<g>` groups. The first draws every outer 4px `--color-pencil` path. The second draws every inner 1.5px `var(--tally-surface)` path. Because of this order, overlapping strokes merge into one outline.
- **Stroke shape.** Each stroke uses the vote `strokePath` with `strokeJitter(key)`, where the key is `${plan.id}|${event.at}`.
- **Contrast.** Chì on paper is 5.2:1 in light and 6.6:1 in dark, above the required 3:1.

**Color rule check.** Nothing on a plan row uses `--color-violet` except the focus ring. Mực tím stays with habit rows. The replacement habit renders as a normal habit row under its own anchor.

**Row height budget**
- Label row: 44px for one line, 68px for two.
- Card: the status line, the 44px button, and Line Q (44px, or 64px when a task wraps).
- A tap on the button never changes the height: only the number in the status line changes.
- After a task in Line Q is ticked, Line Q switches to the next line (another task, then review) or disappears, and focus moves to the avoid button (the pattern of the amber block in `HabitRow`).

**Ordering and collapsing**
- An entry with a live plan is never part of a collapsed run. `quietRuns` treats it like an entry that anchors a habit, so its direct neighbours stay visible too.
- Gaps, the now marker, prep lines and `nextUp` are unchanged.
- The jump pill ignores plans.

**Accessible names**

| Control | Name | Description (`aria-describedby`) |
|---|---|---|
| Label button | "06:32, Lướt điện thoại trên giường, đánh giá: đi ngược, đang bớt" | |
| Avoid button | "Vừa tránh được: Lướt điện thoại trên giường" (it starts with the words it shows) | Nothing logged today: "chạm mỗi khi bạn vừa tránh được". After that: "hôm nay đã ghi {n} lần, chạm mỗi khi bạn vừa tránh được". No `aria-pressed`, because it adds and does not toggle |

No extra live region is added: the toast already announces the new total.

DOM order is label button, avoid button, Line Q.

---

### 13.6 Domain logic

Everything here is pure: no `Date.now`, randomness, DOM or storage.
- **New files:** `domain/breakPlan.ts`, `domain/breakDraft.ts` and `domain/breakCommands.ts`.
- **Exports:** the commands are re-exported from `commands.ts`, and `purity.test.ts` covers the new files.
- **`text.ts`:** exports `keywords()`.
- **`commands.ts`:** exports `appendUnder` for `breakCommands.ts`.

**Constants:** `AVOID_DAILY_CAP = 20`, `FIRST_REVIEW_DAYS = 7`, `NEXT_REVIEW_DAYS = 28`, `SNOOZE_REVIEW_DAYS = 7`, `ROW_WINDOW_DAYS = 28`, `SHEET_WINDOW_DAYS = 84`, `SLIP_CHECK_FRESH_DAYS = 7`, `SLIP_WALK_DAYS = 14`.

#### Derivations (`breakPlan.ts`)

```ts
isLive(p: BreakPlan): boolean                         // p.status === 'active'
livePlanFor(data, entryId): BreakPlan | undefined     // live plan on entryId (newest createdAt if repair missed one)
latestPlanFor(data, entryId): BreakPlan | undefined   // any status, newest createdAt
canStartPlan(data, entryId):
  { ok: true } | { ok: false; reason: 'notFound' | 'bookend' | 'notMinus' | 'hasPlan'; planId?: Id }
// notFound: unknown or archived; bookend: role set; notMinus: rating !== '-'; hasPlan: livePlanFor exists

precedingEntry(data, entryId): ScorecardEntry | undefined   // previous active entry by order; undefined for the first
anchorAbove(data, entryId, preferredId?): AnchorRef | undefined
// start at preferredId when it names an active entry with order < the entry's order, else precedingEntry;
// walk upward while the candidate has a live plan; never the sleep bookend; undefined when nothing is left
cueEntry(data, plan): ScorecardEntry | undefined
// plan.cue.precedingEntryId when active and earlier than the plan entry, else precedingEntry(data, plan.entryId).
// Handles archive and Lên/Xuống without rewriting the plan.
replacementAnchor(data, plan): AnchorRef | undefined  // anchorAbove(data, plan.entryId, plan.cue.precedingEntryId)

avoidedTotal(plan): number
avoidedOn(plan, date): number
afterReview(review: PlanReview | undefined): (ev: PlanEvent) => boolean
// the events the review has not seen: every event when undefined; with review.at, ev.at > review.at
// (an event logged later on the review day goes to the next review); without at, ev.date > review.on
avoidedBetween(plan, from: DateKey | PlanReview | undefined, toInclusive: DateKey): number
// avoided events dated <= toInclusive and after `from`: a DateKey is exclusive; a review uses afterReview
slipOn(plan, date): PlanEvent | undefined
avoidStrokes(plan, today, windowDays): TallyStroke[]
// avoided events with date in (today − windowDays, today], chronological by (date, at); key `${plan.id}|${at}`

latestSlip(plan, today): DateKey | undefined          // newest slip date <= today
slipRun(plan, entry: ScorecardEntry | undefined, today): number
// from latestSlip, walk calendar days backwards, at most SLIP_WALK_DAYS days (latestSlip − 13 .. latestSlip):
//   the day has a slip                         -> count += 1
//   else the day is scheduled (entryScheduledOn; true when entry is undefined) or has any event -> stop
//   else (not scheduled, no event)             -> skip
// So a scheduled day between two slips breaks the run whether it holds an avoidance or nothing:
// the app does not guess what happened. An avoidance logged on an unscheduled day breaks it too, the
// same day rule as planRecoveries. Events after today are ignored.
slipRunNotes(plan, entry, today): string[]            // non-empty cueNotes of the slips counted by slipRun, newest first
slipCheckDue(plan, entry, today): boolean
// isLive && slipRun >= 2 && diffDays(today, latestSlip) <= SLIP_CHECK_FRESH_DAYS
//   && !(slipCheckAckOn && slipCheckAckOn >= latestSlip)
planRecoveries(plan, entry, today): number
// for each slip day s <= today: n = the first day after s (<= today) that is scheduled or has any event;
// count it when n has an avoided event and no slip

reviewDue(plan, today): boolean                       // isLive && reviewOn !== undefined && today >= reviewOn
pendingTasks(plan): { lever: PlanTaskLever; task: PlanTask }[]   // no doneAt, invisible order then difficult order
planLine(plan, entry, today): PlanLine
// ended -> null; slipCheckDue -> check; else first pendingTask -> task; else reviewDue -> review; else null
planRow(data, plan, today): PlanRow                   // for buildTimeline
usedLevers(plan): BreakLever[]                        // law order; hide/block by non-empty lists, attract/contract by any text

planTopic(label): 'phone' | 'video' | 'game' | 'sweets' | 'smoking' | 'drinking' | 'shopping' | 'other'
// each topic is a keywords() predicate (text.ts accent rule: accented input must match the keyword's
// diacritics; input with no diacritics matches the folded keyword). Whole words. First match in this order:
// phone    ['điện thoại','lướt','mạng xã hội','facebook','tiktok','zalo','instagram','reels']
// video    ['youtube','phim','netflix','tivi','tv']
// game     ['game','chơi game']
// sweets   ['đồ ngọt','bánh ngọt','kẹo','snack','ăn vặt','trà sữa']
// smoking  ['thuốc lá','hút thuốc']
// drinking ['bia','rượu','nhậu']
// shopping ['mua sắm','shopee','lazada','mua online','săn sale']
looksRecurring(text): boolean
// keywords(['mỗi lần','mỗi khi','sau mỗi','trước mỗi','mỗi ngày','mỗi tối','mỗi sáng']) matches,
// or the first word (accent rule) is 'không', 'tránh' or 'chỉ'
replacementChips(plan): string[]
// need set and not 'other' -> vi.wizard.replacement.chips[need];
// need unset -> from feelings, first match: tired -> rest; stressed|anxious -> stress; lonely -> connection;
// bored -> entertainment; else []
```

#### Plan draft (`breakDraft.ts`)

```ts
newBreakDraft(data, entryId, startedAt): BreakDraft
// identityId undefined; precedingEntryId = precedingEntry(...)?.id; feelings []; hide []; block [];
// statementKind 'iAmNot'
BREAK_STEPS: readonly BreakStep[] = ['cue', 'levers', 'review']
validateBreakStep(step, draft): { ok: boolean; missing?: 'task' }
// levers and review: missing 'task' when hide and block hold no non-empty text
canCommitBreak(draft): boolean                        // at least one non-empty task text
breakDraftHasContent(draft): boolean                  // any task, feeling, need, people, statement text or optional text
```

#### Plan status transitions

| From | Command | To | Side effects |
|---|---|---|---|
| none | `createBreakPlan` | active | `startDate = today`, `reviewOn = today + 7`, `reviews = []` |
| active | `endBreakPlan`, or `archiveEntry` of its entry | ended | `endedAt = now`, `reviewOn` removed |
| ended | any plan command | ended | History never changes. Every plan command throws `PLAN_NOT_ACTIVE` on an ended plan |

#### What happens to the entry

- **Re-rated** (`rateEntry`, `updateEntry`): the plan is untouched. `canStartPlan` follows the new rating for future plans.
- **Archived:** `archiveEntry` ends its live plan in the same command, so one undo restores both. Plans that only use the entry as their cue keep working, because `cueEntry` falls back.
- **Moved** (`moveEntry`, `placeEntryByTime`): the plan is untouched. `cueEntry` falls back to the new neighbour when the stored cue is no longer earlier.
- **Schedule edited:** `slipRun` reads the current schedule. Past events are never rewritten.

#### Interaction with anchors

- **`anchorCandidates`.** An entry with a live plan goes to `unavailable` with `reasons: ['breakPlan']` and score 0. Its tap reason is "Bạn đang bớt “{label}”, nên việc mới không gắn sau nó."
- **`rankFirstHabitAnchors`** excludes entries with a live plan.
- **`assertAnchorTarget`** (entry targets): a live plan throws `ANCHOR_NOT_ELIGIBLE` with `{ reason: 'breakPlan' }`. This covers `createHabitFromDraft`, `reanchorHabit`, `archiveEntry`'s `reanchorTo` and `moveChildren`.
- **`suggestReanchor`** walks upward past entries with a live plan and falls back to the wake entry, as before.
- **`ReanchorDialog`** leaves out entries with a live plan.
- **Existing children.** Habits already anchored to the entry when a plan starts stay where they are. The dependents block after ending offers to move them.

#### Commands

All commands have the shape `(data, input, ctx) => AppData`. They do not bump `rev`, and a no-op returns `data` unchanged.

| Command | Input | Rules | Errors |
|---|---|---|---|
| `createBreakPlan` | `{ draft: BreakDraft; id?: Id }` | Trims text. Drops empty optional objects. Builds `statement` from `statementKind` and `statementText` (none when the text is empty). Dedupes tasks with `sameText` across both lists. Each task gets `createdAt = now`. `identityId` must be active. `precedingEntryId` must be active and earlier than the entry | `NOT_FOUND {entryId}`; `PLAN_NOT_ELIGIBLE {reason: 'bookend' \| 'notMinus' \| 'hasPlan'}`; `PLAN_INCOMPLETE`; `INVALID_INPUT` (archived identity, a cue that is not earlier, bad codes, an id that already exists) |
| `updateBreakPlan` | `{ id; patch: Partial<Pick<BreakPlan, 'identityId' \| 'statement' \| 'cue' \| 'need' \| 'needNote' \| 'unattractive' \| 'unsatisfying'>> }` | A key present with `undefined` clears it. Empty text clears it. A `statement` with empty text clears the statement. Same checks as create | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT` |
| `addPlanTask` | `{ planId; lever: PlanTaskLever; text; id? }` | The text must not be empty or a duplicate (`sameText` across both lists) | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT {reason: 'empty' \| 'duplicate'}` |
| `completePlanTask` / `uncompletePlanTask` | `{ planId; taskId }` | Setting the current state again is a no-op | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `removePlanTask` | `{ planId; taskId }` | At least one task must remain across both lists | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT {reason: 'lastTask'}` |
| `logAvoided` | `{ planId }` | Appends `{ date: ctx.today, at: ctx.now, type: 'avoided' }` | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT {reason: 'dailyCap'}` when today already has 20 |
| `unlogAvoided` | `{ planId }` | Removes today's latest avoided event. A no-op when there is none | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `logSlip` | `{ planId; cueNote?: string; date?: DateKey }` | One per day. The first call appends `{ date: today, at: now, type: 'slip' }`. A repeat only updates `cueNote` (`undefined` keeps it, empty clears it). With `date`, only the `cueNote` of the slip on that date changes, and there is no change when that date has no slip: it never appends, so a slip dialog left open past the day boundary never logs a second slip | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT` (a `date` that is not a DateKey) |
| `clearSlip` | `{ planId }` | Removes today's slip. A no-op when there is none | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `ackSlipCheck` | `{ planId }` | `slipCheckAckOn = latestSlip(plan, today)`, the slip being acknowledged, not the calendar day, so a slip logged after the ack (even later the same day) brings the check back. A no-op without a slip | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `recordPlanReview` | `{ planId; helped?; cue? }` | Appends `{ on: today, at: now, … }`, or replaces a review already recorded today (the replacement takes the new `at`). Sets `reviewOn = today + 28` | `NOT_FOUND`; `PLAN_NOT_ACTIVE`; `INVALID_INPUT` (a `helped` lever not in `usedLevers`) |
| `snoozePlanReview` | `{ planId }` | `reviewOn = today + 7`. A no-op when the review is not due | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `endBreakPlan` | `{ id }` | As in the transition table | `NOT_FOUND`; `PLAN_NOT_ACTIVE` |
| `moveChildren` (in `commands.ts`) | `{ entryId; to: AnchorRef }` | Moves the entry's direct non-retired children under `to` via `appendUnder`, after `assertAnchorTarget`, keeping their order. A no-op when there are none | `NOT_FOUND`; `ANCHOR_NOT_ELIGIBLE` |
| `archiveEntry` (changed) | as in v1 | Also ends the entry's live plan | as in v1 |
| `createHabitFromDraft` (changed) | as in v1 | When `draft.breakPlanId` names a live plan, sets its `replacementHabitId` to the new habit's id. When that plan's two-slips check is due, the same update also acks it, as `ackSlipCheck` does: the replacement is one of the ways the check offers to adjust. A missing or ended plan is ignored | as in v1 |

`errors.ts` gains `PLAN_NOT_ELIGIBLE`, `PLAN_INCOMPLETE` and `PLAN_NOT_ACTIVE`.

**Undo labels**
- `logAvoided`, `unlogAvoided`, `clearSlip`, `endBreakPlan` and `moveChildren` use their toast texts.
- `logSlip` has no undo label, because it shows a dialog and `Bỏ ghi lỡ` is the correction.
- `createBreakPlan` has none, because ending the plan is its undo.

#### Unit tests to write (Vitest, `domain` project, both TZ runs)

| File | Tests |
|---|---|
| `breakPlan.test.ts` | `canStartPlan`: each reason. `precedingEntry`: the first entry, and after the wake entry. `cueEntry`: keeps the stored cue; falls back after the cue is archived; falls back after a move puts the cue below. `anchorAbove`/`replacementAnchor`: skip an entry with a live plan, never return sleep, undefined at the top. `avoidedOn` and `avoidStrokes`: window edges (27, 28, 29 days) and order. `slipRun` on a daily entry: slip, slip → 2; slip, avoided, slip → 1; slip, quiet ×3, slip → 1; a day with a slip and 3 avoidances counts as a slip; future events ignored. `slipRun` on a weekdays entry: slip Fri, slip Mon → 2; slip Fri, avoided Sat, slip Mon → 1. A slip logged on an unscheduled day counts. `afterReview`: by `at` when set, else by `on`. The walk stops after 14 days. `slipRunNotes`. `slipCheckDue`: freshness 7 vs 8 days; cleared by an ack on the latest slip day; shown again after a new slip; false when ended. `planRecoveries`: slip then avoided on the next scheduled day → 1; slip, quiet day, avoided → 0. `reviewDue`: false at start+6, true at start+7, false when ended. `planLine` priority: check > task > review, and null when ended. `planTopic`: the table; "Cãi nhau với con" → other; "Gõ phím" → other; "Kéo chăn ngủ tiếp" → other; "Đá banh" → other; "Đọc bìa sách" → other; "nhau bia" (no diacritics) → drinking; "Lướt điện thoại trên giường" → phone; "Xem YouTube trên sofa" → video. `looksRecurring`: "Đăng xuất app sau mỗi lần dùng" → true; "Không mua đồ ngọt" → true; "Chuyển cục sạc ra khỏi phòng ngủ" → false. `replacementChips`: by need, from feelings, empty for 'other' |
| `breakDraft.test.ts` | `newBreakDraft` defaults (no identity, iAmNot, the preceding entry). `validateBreakStep` levers reports missing 'task' when only whitespace texts exist. `canCommitBreak`. `breakDraftHasContent` |
| `breakCommands.test.ts` | `createBreakPlan`: happy path (startDate, reviewOn = +7, task ids, active, dedupe, statement built or omitted); every error. `logAvoided`: the 20th is ok and the 21st gives `dailyCap`; at 00:40 with dayStart 04:00 the event date is yesterday's DateKey; ended rejects. `unlogAvoided` removes only today's latest. `logSlip`: once per day; a repeat updates the note; an empty note clears it; with a `date`, edits only that slip and never appends. `clearSlip`. `ackSlipCheck`: stores the latest slip, and a slip logged later the same day re-opens the check. `recordPlanReview`: sets `at` and +28, replaces a same-day review with the new `at`, rejects an unused lever. `snoozePlanReview`: +7 when due, no-op otherwise. `endBreakPlan` transition and no-op. `removePlanTask` `lastTask`. `moveChildren` appends after the target's existing children in order, and rejects a target with a live plan. `archiveEntry` ends the live plan, and undo (snapshot) restores it. `createHabitFromDraft` links the replacement and ignores an ended plan |
| `anchors.test.ts` (added) | A live-plan entry lands in `unavailable` with 'breakPlan'. `rankFirstHabitAnchors` excludes it even after re-rating to '='. `assertAnchorTarget` throws `ANCHOR_NOT_ELIGIBLE {reason:'breakPlan'}`. `suggestReanchor` walks past it |
| `timeline.test.ts` (added) | An entry item carries `plan` iff it has a live plan. An ended plan gives no `plan`. A live-plan entry and its neighbours never collapse. `planRow.recent` matches the strokes |
| `validation.test.ts` (added) | v2 plan round trip. Unknown feeling → INVALID_INPUT. Status 'paused' → INVALID_INPUT. Unknown `entryId` → INVALID_INPUT. Repairs: two live plans on one entry; a live plan on an archived entry; a live plan on a bookend; ended without `endedAt`; active without `reviewOn`. `needNote` dropped unless 'other'. `cueNote` dropped on avoided events. `entries.*.breakPlanId` dropped |
| `migrations.test.ts` (updated) | `MIGRATIONS` has length 1. The v1 fixture migrates to v2 with `breakPlans: {}` and no `breakPlanId`. The v2 fixture validates unchanged. A v3 document → `SCHEMA_NEWER` |
| `seed.test.ts` (added) | Demo plans P1 and P2 (§13.8) give the listed states for 7 consecutive values of `today` |
| `copy.test.ts` (added) | Walks `vi.breakPlan`. Lints the outputs of `contractText`, `planCueLine` and `statementLine`. Every new interpolation takes only strings or numbers. Every `suggest` chip passes `!looksRecurring` |

---

### 13.7 Copy (ready for `src/copy/vi/breakPlan.ts`, plus additions to existing files)

Every interpolation takes only strings or numbers, so the copy lint can render it. "Thỏa", "Xóa", "Hủy" and "khỏe" follow §10. Every suggested task starts with a verb you do once.

```ts
// src/copy/vi/breakPlan.ts
import { placePhrase } from '../sentences';

export const breakPlan = {
  // ----- start: entry sheet, pick screen -----
  start: 'Bớt việc này',
  startHint: 'Không cần bỏ ngay. Nếp giúp bạn đổi vài thứ quanh việc này để nó khó xảy ra hơn.',
  live: (n: number) => `Đang bớt việc này. Đã tránh ${n} lần.`,
  open: 'Xem kế hoạch bớt',
  previous: (n: number) => `Kế hoạch trước: đã tránh ${n} lần`,
  deleted: (label: string) => `Đã xóa “${label}”. Kế hoạch bớt việc này cũng đã kết thúc.`,
  pickTitle: 'Chọn việc muốn bớt',
  pickLead: 'Đây là những việc bạn đã đánh giá là đi ngược. Chọn một việc để lập kế hoạch bớt.',
  pickSub: (time: string, place: string) => `${time}, ${place}`,
  pickLive: (n: number) => `Đang bớt, đã tránh ${n} lần`,
  pickEmpty: 'Chưa có việc nào được đánh giá là đi ngược. Bạn có thể đánh giá lại ngày của mình.',
  pickRate: 'Đánh giá lại',

  // ----- wizard frame -----
  lead: (label: string) => `Bớt: ${label}`,
  progress: (i: number, n: number) => `Bước ${i} trên ${n}`,
  next: 'Tiếp',
  closeTitle: 'Bỏ kế hoạch đang làm dở?',
  closeBody: 'Những gì bạn vừa chọn sẽ không được giữ.',
  closeConfirm: 'Bỏ',
  closeKeep: 'Làm tiếp',

  cue: {
    title: 'Điều gì xảy ra ngay trước đó?',
    sub: 'Thói quen thường bắt đầu từ một tín hiệu. Thấy rõ tín hiệu thì dễ đổi hơn.',
    before: (what: string) => `Ngay trước: ${what}`,
    change: 'Đổi',
    listLabel: 'Việc ngay trước đó',
    feelingsLabel: 'Lúc đó bạn thường cảm thấy thế nào?',
    feelings: { tired: 'Mệt', bored: 'Chán', stressed: 'Căng thẳng', anxious: 'Lo lắng', lonely: 'Cô đơn', neutral: 'Bình thường' },
    needLabel: 'Việc này đang đáp ứng nhu cầu gì?',
    needs: {
      stress: 'Giảm căng thẳng',
      rest: 'Nghỉ cho đỡ mệt',
      entertainment: 'Giải trí',
      connection: 'Kết nối',
      avoidance: 'Tránh việc khó',
      other: 'Khác',
    },
    needOther: 'Nhu cầu đó là gì?',
    needOtherPlaceholder: 'Ví dụ: cho có việc trong tay',
    peopleToggle: 'Thêm người thường ở cạnh lúc đó (không bắt buộc)',
    peopleLabel: 'Ai thường ở cạnh bạn lúc đó?',
    peoplePlaceholder: 'Ví dụ: một mình, đồng nghiệp',
  },

  levers: {
    title: 'Làm cho việc này khó xảy ra hơn',
    sub: 'Chọn ít nhất một thay đổi làm một lần rồi để đó. Đổi chỗ để đồ thường dễ hơn cố nhịn mỗi ngày.',
    hideAsk: 'Làm sao để không nhìn thấy tín hiệu?',
    blockAsk: 'Làm sao để việc này mất công hơn?',
    blockNote: 'Một quyết định làm một lần, có tác dụng lâu dài.',
    write: 'Viết cách khác',
    hidePlaceholder: 'Ví dụ: cất điều khiển TV vào ngăn kéo',
    blockPlaceholder: 'Ví dụ: đăng xuất tài khoản xem phim trên TV',
    add: 'Thêm',
    remove: 'Bỏ',
    removeName: (text: string) => `Bỏ: ${text}`,
    recurring: 'Việc này nghe như phải nhớ làm mỗi lần. Thử một thay đổi làm một lần rồi để đó, ví dụ: chuyển cục sạc ra khỏi phòng ngủ.',
    missing: 'Chọn hoặc viết ít nhất một việc.',
    lastTask: 'Kế hoạch cần ít nhất một việc làm một lần.',
    why: 'Vì sao làm ngược bốn đòn bẩy?',
  },

  /** Lever names in law order: headings, lever buttons, review radios, edit titles. */
  leverNames: { hide: 'Khó thấy hơn', attract: 'Kém hấp dẫn hơn', block: 'Khó làm hơn', contract: 'Kém thỏa mãn hơn' },

  /** Task suggestions by planTopic(label). Each starts with a verb you do once. */
  suggest: {
    hide: {
      phone: ['Chuyển cục sạc ra khỏi phòng ngủ', 'Đặt một đồng hồ báo thức riêng cạnh giường', 'Gỡ app khỏi màn hình chính'],
      video: ['Kê lại sofa để không hướng thẳng vào TV', 'Tắt thông báo của app xem video'],
      game: ['Gỡ game khỏi màn hình chính', 'Cất máy chơi game vào tủ có cửa'],
      sweets: ['Dọn đồ ngọt khỏi bàn và quầy bếp', 'Cất đồ ăn vặt lên ngăn tủ cao'],
      smoking: ['Bỏ bật lửa, gạt tàn ra khỏi nhà', 'Bỏ thuốc ra khỏi túi áo và xe'],
      drinking: ['Đem bia rượu ra khỏi tủ lạnh', 'Cất ly uống bia vào tủ trên cao'],
      shopping: ['Tắt thông báo khuyến mãi', 'Gỡ app mua sắm khỏi màn hình chính'],
      other: ['Cất thứ gợi ra việc này khỏi tầm mắt'],
    },
    block: {
      phone: ['Đăng xuất mạng xã hội, không lưu mật khẩu', 'Hẹn giờ tắt wifi lúc 23:00', 'Bật giới hạn thời gian cho app'],
      video: ['Đăng xuất tài khoản xem video trên TV', 'Tắt tự động phát tập tiếp theo'],
      game: ['Đăng xuất game, không lưu mật khẩu', 'Hẹn giờ máy tự tắt lúc 22:30'],
      sweets: ['Cất đồ ngọt vào hộp kín ở ngăn dưới cùng', 'Bỏ đồ ăn vặt khỏi danh sách đi chợ'],
      smoking: ['Bỏ hết thuốc đang có trong nhà', 'Gửi thuốc còn lại cho người thân giữ'],
      drinking: ['Gỡ app giao đồ uống khỏi điện thoại', 'Bỏ hết bia rượu đang có trong nhà'],
      shopping: ['Xóa thẻ đã lưu trong app mua sắm', 'Đăng xuất app mua sắm, không lưu mật khẩu'],
      other: ['Cất đồ dùng cho việc này vào chỗ khó lấy'],
    },
  },

  review: {
    title: (label: string) => `Kế hoạch bớt: ${label}`,
    cue: (what: string) => `Tín hiệu: ${what}`,
    tasksHeading: 'Việc làm một lần',
    howToTrack: 'Từ hôm nay, mỗi lần vừa tránh được, chạm vào ô có dấu cộng ở dòng này trong Ngày.',
    whoLabel: 'Bớt việc này giúp bạn trở thành ai?',
    whoOption: (statement: string) => `Tôi là người ${statement}`,
    whoUnsure: 'Chưa rõ, để sau',
    whoHint: 'Mỗi lần tránh được là thêm một lần bạn sống như người này.',
    statementLabel: 'Câu cho phiên bản mới của bạn (không bắt buộc)',
    statementKinds: { iAmNot: 'Tôi không phải người', iAm: 'Tôi là người' },
    statementPlaceholderIAm: 'để điện thoại ngoài phòng ngủ',
    statementPlaceholderIAmNot: (label: string) => label, // caller passes lowerFirst(entry.label)
    more: 'Thêm cho chắc (không bắt buộc)',
    moreSub: 'Điền điều nào bạn nghĩ ra ngay, còn lại để sau.',
    reframeLabel: 'Không làm việc này, ngay lúc đó bạn được gì?',
    reframePlaceholder: 'Dậy nhẹ đầu, có thời gian uống cốc nước',
    callLabel: 'Câu để nói thành tiếng khi sắp làm',
    callPlaceholder: 'Mình sắp … Việc này sẽ khiến …',
    callHint: 'Đọc to câu này khi tay bắt đầu làm theo thói quen.',
    partnerLabel: 'Ai sẽ cùng bạn giữ cam kết?',
    partnerPlaceholder: 'Tên một người bạn tin',
    consequenceLabel: 'Nếu không giữ được, tôi sẽ …',
    consequencePlaceholder: 'rửa bát cả tuần',
    contractNote: 'Sau khi bắt đầu, bạn có thể tạo thẻ cam kết để gửi cho người đó.',
    pacing: (label: string) => `Bạn đang bớt “${label}”. Bớt từng việc một thường dễ giữ hơn.`,
    start: 'Bắt đầu bớt',
    edit: 'Quay lại sửa',
    started: 'Đã bắt đầu kế hoạch bớt. Mỗi lần vừa tránh được, chạm vào ô có dấu cộng ở dòng này.',
    failed: 'Chưa lưu được kế hoạch. Hãy thử lại.',
  },

  // ----- timeline row -----
  row: {
    avoidName: (label: string) => `Vừa tránh được: ${label}`,
    avoidHint: 'chạm mỗi khi bạn vừa tránh được',
    avoidHintSome: (n: number) => `hôm nay đã ghi ${n} lần, chạm mỗi khi bạn vừa tránh được`,
    count: (n: number) => `Đã tránh ${n} lần`,
    empty: 'Mỗi lần vừa tránh được, chạm vào ô có dấu cộng.',
    pileName: (label: string, total: number, recent: number) =>
      `Kế hoạch bớt ${label}: đã tránh ${total} lần, ${recent} lần trong 4 tuần gần đây`,
    entryActive: 'đang bớt',
    taskLine: (text: string) => `Làm một lần: ${text}`,   // caller passes lowerFirst(text)
    check: 'Kế hoạch cần chỉnh một chút',
    review: 'Đến lúc nhìn lại kế hoạch này',
    logged: (n: number) => `Đã ghi thêm một lần tránh được. Tổng cộng ${n} lần.`,
    loggedFor: (n: number, statement: string) =>
      `Đã ghi thêm một lần tránh được, đúng với người ${statement}. Tổng cộng ${n} lần.`,
    cap: 'Mỗi ngày ghi được tối đa 20 lần.',
    taskDone: (label: string) => `Đã xong. Từ giờ “${label}” sẽ khó xảy ra hơn.`,
  },

  // ----- plan sheet -----
  sheet: {
    title: (label: string) => `Bớt: ${label}`,
    endedTitle: (label: string) => `Kế hoạch đã kết thúc: ${label}`,
    call: (text: string) => `Nói thành tiếng: “${text}”`,
    reviewDue: 'Đến lúc nhìn lại kế hoạch này',
    reviewOpen: 'Nhìn lại',
    reviewLater: 'Để sau',
    reviewSnoozed: 'Đã dời lần nhìn lại sang tuần sau.',
    pileHeading: 'Những lần đã tránh',
    pileLabel: (n: number, w: number) => `Đã tránh ${n} lần, ${w} lần trong 12 tuần gần đây`,
    total: (n: number) => `Tổng cộng ${n} lần`,
    pileEmpty: 'Chưa có lần nào. Mỗi lần tránh được là một nét ở đây.',
    recoveries: (n: number) => `Đã quay lại ngay sau khi lỡ: ${n} lần`,
    today: 'Hôm nay',
    avoid: 'Vừa tránh được',
    todayCount: (n: number) => `Hôm nay đã tránh ${n} lần.`,
    unlog: 'Ghi nhầm, bỏ 1 lần',
    unlogged: 'Đã bỏ 1 lần ghi nhầm.',
    slip: 'Hôm nay lỡ làm',
    slipLogged: 'Hôm nay đã ghi lỡ một lần.',
    slipNote: (note: string) => `Tín hiệu lúc đó: ${note}`,
    slipEdit: 'Sửa ghi chú',
    slipClear: 'Bỏ ghi lỡ',
    slipCleared: 'Đã bỏ ghi lỡ hôm nay.',
    leversHeading: 'Cách bớt',
    add: 'Thêm',
    edit: 'Sửa',
    contractRow: (partner: string, consequence: string) => `${partner} cùng giữ. Nếu không giữ được: ${consequence}`,
    contractPartnerOnly: (partner: string) => `${partner} cùng giữ`,
    contractConsequenceOnly: (consequence: string) => `Nếu không giữ được: ${consequence}`,
    contractMake: 'Tạo thẻ cam kết',
    replacementHeading: 'Thói quen thay thế',
    replacementAsk: (cue: string) => `Muốn có một thói quen khác đáp ứng cùng nhu cầu, gắn sau “${cue}”?`,
    replacementAdd: 'Thêm thói quen thay thế',
    replacementNone: 'Chưa có việc nào trước đó để gắn thói quen thay thế.',
    replacementVotes: (n: number) => `${n} phiếu`,
    loopHeading: 'Vòng thói quen',
    cueRow: (what: string) => `Tín hiệu: ${what}`,
    feelingsRow: (list: string) => `Cảm giác lúc đó: ${list}`,
    needRow: (need: string) => `Nhu cầu: ${need}`,
    peopleRow: (people: string) => `Ai ở cạnh: ${people}`,
    whoRow: 'Người bạn đang trở thành',
    editEntry: 'Sửa việc này',
    end: 'Kết thúc kế hoạch',
    endTitle: (label: string) => `Kết thúc kế hoạch bớt “${label}”?`,
    endBody: 'Số lần đã tránh vẫn được giữ. Cứ để nguyên những thay đổi đã làm quanh việc này, vì tín hiệu cũ có thể quay lại. Việc này vẫn ở trong ngày của bạn để bạn đánh giá lại khi muốn.',
    endConfirm: 'Kết thúc',
    endKeep: 'Giữ lại',
    ended: 'Đã kết thúc kế hoạch.',
    endedOn: (date: string, n: number) => `Đã kết thúc ngày ${date}. Đã tránh ${n} lần.`,
    rerate: 'Đánh giá lại việc này',
    restart: 'Bắt đầu kế hoạch mới',
    dependentsOne: (habit: string, target: string) =>
      `“${habit}” đang gắn sau việc này. Khi bạn bớt được việc này, thói quen đó dễ mất tín hiệu. Chuyển sang gắn sau “${target}”?`,
    dependentsMany: (n: number, target: string) =>
      `Có ${n} thói quen đang gắn sau việc này. Khi bạn bớt được việc này, chúng dễ mất tín hiệu. Chuyển sang gắn sau “${target}”?`,
    dependentsMove: 'Chuyển',
    dependentsKeep: 'Giữ nguyên',
    dependentsMoved: (n: number, target: string) => `Đã chuyển ${n} thói quen sang sau “${target}”.`,
    why: 'Vì sao làm ngược bốn đòn bẩy?',
  },

  slipDialog: {
    title: 'Đã ghi. Tín hiệu lúc đó là gì?',
    editTitle: 'Tín hiệu lúc đó là gì?',
    body: 'Số lần đã tránh vẫn giữ nguyên. Một lần lỡ là chuyện bình thường.',
    placeholder: 'Ví dụ: vừa tắt báo thức, còn nằm trên giường',
    suggestLabel: 'Gợi ý',
    callHint: (text: string) => `Lần tới, thử nói: “${text}”`,
    save: 'Lưu',
    skip: 'Bỏ qua',
  },

  check: {
    title: 'Kế hoạch này cần chỉnh một chút',
    sub: 'Hai lần gần đây đều lỡ. Thường là do một đòn bẩy còn yếu, không phải do bạn.',
    pending: 'Còn việc làm một lần chưa xong:',
    pick: 'Chọn một đòn bẩy để chỉnh:',
    replacement: 'Hoặc thêm một thói quen thay thế',
    later: 'Để sau',
  },

  /** Slip notes on the check block and the review. */
  slipNotes: (list: string) => `Lúc lỡ: ${list}.`,

  edit: {
    titles: {
      who: 'Người bạn đang trở thành',
      cue: 'Tín hiệu và nhu cầu',
      hide: 'Khó thấy hơn',
      attract: 'Kém hấp dẫn hơn',
      block: 'Khó làm hơn',
      contract: 'Kém thỏa mãn hơn',
    },
    /** B2 hide/block: suggestions not yet in the plan, listed as add buttons under the tasks. */
    suggestions: 'Gợi ý',
    addName: (text: string) => `Thêm: ${text}`,
    done: 'Xong',
  },

  reflect: {
    titleFirst: 'Một tuần với kế hoạch này',
    titleLater: 'Nhìn lại kế hoạch này',
    sinceStart: (n: number) => `Từ khi bắt đầu: đã tránh ${n} lần.`,
    sinceLast: (n: number) => `Từ lần nhìn lại trước: đã tránh ${n} lần.`,
    tasksAsk: 'Bạn đã làm xong việc nào?',
    helpedAsk: 'Cách nào giúp nhất?',
    unsure: 'Chưa rõ',
    cueAsk: 'Tín hiệu còn đó không?',
    cueAnswers: { present: 'Vẫn còn như cũ', less: 'Đã ít hơn', gone: 'Gần như không còn' },
    goneNote: 'Nếu việc này không còn kéo bạn nữa, bạn có thể kết thúc kế hoạch và đánh giá lại nó. Những thay đổi đã làm thì cứ để nguyên.',
    adjustAsk: 'Muốn chỉnh phần nào?',
    noReplacement: 'Chưa có thói quen thay thế. Một thói quen tốt đáp ứng cùng nhu cầu thường giúp bớt dễ hơn.',
    keep: 'Giữ nguyên kế hoạch',
    saved: 'Đã lưu lần nhìn lại. Lần tới sau 4 tuần.',
  },

  contract: {
    title: 'Thẻ cam kết',
    heading: 'Thẻ cam kết',
    from: (date: string, label: string) => `Từ ${date}, tôi bớt “${label}”.`,
    how: (list: string) => `Cách của tôi: ${list}.`,
    consequence: (text: string) => `Nếu không giữ được, tôi sẽ ${text}.`,
    partner: (name: string) => `Người cùng giữ cam kết: ${name}.`,
    sign: 'Ký tên: ________',
    signPartner: (name: string) => `${name} ký: ________`,
    note: 'Nếp không tự gửi gì cho ai. Bạn chọn người nhận trong bảng chia sẻ của máy.',
    share: 'Chia sẻ',
    edit: 'Sửa',
    copied: 'Đã chép nội dung thẻ. Dán vào tin nhắn để gửi.',
    manual: 'Máy này chưa chia sẻ được. Hãy chọn và chép đoạn trên.',
  },

  // ----- statement lines (sheet, contract) -----
  statementIAm: (text: string) => `Tôi là người ${text}.`,
  statementIAmNot: (text: string) => `Tôi không phải người ${text}.`,
  /** planCueLine part: "ở {place}" */
  cuePlace: (location: string) => `ở ${placePhrase(location)}`,
} as const;
```

**Additions to existing copy files**

```ts
// copy/vi/today.ts
entryName: (time, label, ratingSpoken, scheduledToday, planState?: string) => // planState: vi.breakPlan.row.entryActive
  [time, label, ratingSpoken ? `đánh giá: ${ratingSpoken}` : undefined, scheduledToday ? undefined : 'hôm nay không có', planState]
    .filter(Boolean).join(', '),

// copy/vi/wizard.ts
anchor: { …, unavailableBreak: (label: string) => `Bạn đang bớt “${label}”, nên việc mới không gắn sau nó.` },
replacement: {
  lead: (label: string, need: string) => `Thay cho “${label}”, cùng đáp ứng nhu cầu: ${need}.`,
  leadNoNeed: (label: string) => `Thay cho “${label}”.`,
  suggestLabel: 'Gợi ý',
  reviewLine: (label: string) => `Thói quen này thay cho “${label}”.`,
  chips: {
    stress: ['Hít thở chậm 5 phút', 'Đi bộ quanh nhà 10 phút'],
    rest: ['Nhắm mắt nghe một bài nhạc', 'Duỗi người vài động tác rồi ngồi dậy'],
    entertainment: ['Đọc sách 20 phút', 'Nghe nhạc không nhìn màn hình'],
    connection: ['Gọi điện cho người nhà', 'Nhắn hỏi thăm một người bạn'],
    avoidance: ['Làm việc khó trong 10 phút', 'Viết ra bước đầu tiên của việc khó'],
  },
},

// copy/vi/identities.ts
planRow: (label: string) => `Bớt: ${label}`,
planSub: (n: number) => `Đã tránh ${n} lần`,
plansHeading: 'Đang bớt',

// copy/vi/about.ts
tools: { …, breakPick: 'Chọn việc muốn bớt' },

// copy/vi/settings.ts (changed)
handHint: 'Đổi bên của nút ghi lại trên các dòng thói quen và các việc đang bớt.',
```

**`copy/sentences.ts` additions** (linted explicitly in `copy.test.ts`)

- `planCueLine(label, timeMin?, location?)` returns, for example, "Chuông báo thức reo, 06:30, ở phòng ngủ". Missing parts are left out.
- `statementLine(kind, text)` returns `statementIAm` or `statementIAmNot`.
- `avoidLoggedLine(total, statement?)` returns `row.loggedFor(total, clause(statement))`, or `row.logged(total)` when there is no statement text.
- `slipNotesLine(notes)` returns `slipNotes` of the notes, each run through clause, joined with "; ". It returns '' when no note has text.
- `noteWithChip(note, chip)` returns the chip lowercased when the note is empty, or "{clause(note)}, {chip lowercased}" otherwise.
- `contractText({ statement?, dateLong, label, tasks, consequence?, partner? })` builds these lines in order, leaving out any that are missing, and joins them with "\n":
  1. heading;
  2. the statement line (when set);
  3. `from` (always);
  4. `how`, with the task texts lowercased via `lowerFirst` and joined with "; ";
  5. `consequence`;
  6. `partner`;
  7. `sign`, followed by "   " + `signPartner` when there is a partner.

**Lint correction** (`copy.test.ts`). The tone-placement rule exempts "qu", because the "u" there belongs to the consonant: `/(o[áàảãạ]|o[éèẻẽẹ]|(?<!q)u[ýỳỷỹỵ])(?!\p{L})/iu`. No v1.1 string relies on this. The fix only stops "quý" and "quỹ" from being flagged by mistake.

---

### 13.8 Build plan

#### Files by owner

**Domain**

| File | Change |
|---|---|
| `src/domain/types.ts` | Final `BreakPlan`, `PlanTask`, `PlanEvent`, `PlanReview`, `BreakFeeling`, `BreakNeed`, `BreakLever`, `PlanTaskLever`, `BreakDraft`, `BreakStep`, `TallyStroke`, `PlanLine`, `PlanRow`. `TimelineItem.entry.plan?`. `CandidateReason` gains `'breakPlan'`. `HabitDraft.breakPlanId?`. `ScorecardEntry.breakPlanId` removed. `SCHEMA_VERSION = 2` |
| `src/domain/breakPlan.ts` (new) | The derivations in §13.6 |
| `src/domain/breakDraft.ts` (new) | The draft logic in §13.6 |
| `src/domain/breakCommands.ts` (new) | The plan commands, re-exported from `commands.ts` |
| `src/domain/commands.ts` | `archiveEntry` ends the live plan. `createHabitFromDraft` links the replacement. New `moveChildren`. Exports `appendUnder`. Re-exports |
| `src/domain/text.ts` | Exports `keywords` |
| `src/domain/errors.ts` | `PLAN_NOT_ELIGIBLE`, `PLAN_INCOMPLETE`, `PLAN_NOT_ACTIVE` |
| `src/domain/anchors.ts` | `'breakPlan'` bucket, `assertAnchorTarget`, the `suggestReanchor` skip, the `rankFirstHabitAnchors` exclusion |
| `src/domain/timeline.ts` | `planRow` on entry items. Plan entries are never quiet |
| `src/domain/draft.ts` | `DraftInit.breakPlanId`. `newDraft` carries it into the draft and presets the plan's identity |
| `src/domain/validation.ts` | New `breakPlan` validator and `repairPlans`. Entries stop reading `breakPlanId` |
| `src/domain/migrations.ts` | `MIGRATIONS[0]`, v1 → v2 |
| `src/domain/empty.ts`, `src/domain/seed.ts`, `src/domain/__fixtures__/builders.ts`, `src/domain/testFactories.ts` | Schema version 2, plan builders, demo plans |
| `src/domain/__fixtures__/v2.sample.json` (new) | One active plan (with events and a review) and one ended plan |
| `src/domain/*.test.ts` | The §13.6 tests |

**Demo plans** (`seed.ts`, dates relative to `today`; both entries are DAILY in the seed)

| Plan | Entry, identity | Content | Events | State to hold |
|---|---|---|---|---|
| P1 | Entry 2 "Lướt điện thoại trên giường", identity "giữ sức khỏe" | Start today−9. Cue entry 1. Feelings tired. Need rest. Statement iAmNot "lướt điện thoại trước khi ra khỏi giường". Invisible "Chuyển cục sạc ra khỏi phòng ngủ" (done at −8). Difficult "Đăng xuất mạng xã hội, không lưu mật khẩu" (done at −7). Point-and-call "Mình sắp lướt điện thoại. Việc này sẽ khiến mình dậy muộn." | 14 avoided over days −9..−1, none on −4. One slip at −4 with note "vừa tắt báo thức". Avoided on −3 | `reviewDue` true, `slipCheckDue` false, recoveries 1, row line = review |
| P2 | Entry 18 "Xem YouTube trên sofa", identity "đọc sách" | Start today−5. Cue entry 17 "Ăn tối". Need stress. Difficult "Tắt tự động phát tập tiếp theo" (pending). Partner "Lan". Consequence "rửa bát cả tuần" | Avoided at −5 and −4. Slips at −2 (note "vừa ăn tối xong") and −1 (note "mệt sau giờ làm") | `slipCheckDue` true, `reviewDue` false, row line = check, check block shows the pending task and both notes |

**Copy**

| File | Change |
|---|---|
| `src/copy/vi/breakPlan.ts` (new) | All of §13.7 |
| `src/copy/vi.ts` | Register `breakPlan` |
| `src/copy/vi/today.ts`, `wizard.ts`, `identities.ts`, `about.ts`, `settings.ts` | The additions in §13.7 |
| `src/copy/sentences.ts` | `planCueLine`, `statementLine`, `contractText`, `avoidLoggedLine`, `slipNotesLine`, `noteWithChip`; `LEADING_NAMES` gains YouTube, TikTok, Reels |
| `src/copy/copy.test.ts` | Lint the new builders. The `(?<!q)` fix to `OLD_TONE_PLACEMENT`. Suggestion chips are not `looksRecurring` |

**Platform, UI, store, styles, app**

| File | Change |
|---|---|
| `src/platform/device.ts` | `shareText(title, text): Promise<'shared' \| 'copied' \| 'cancelled' \| 'unavailable'>`. Tries Web Share with text, then `navigator.clipboard.writeText`, then returns `'unavailable'` |
| `src/ui/Tally.tsx` and `Tally.module.css` | `strokes: readonly TallyStroke[]`. `ink?: 'violet' \| 'pencil'`; pencil means no grid, two path groups (outer Chì, inner `--tally-surface`) and a Chì count |
| `src/styles/tokens.css` | `--tally-surface: var(--color-paper)` |
| `src/ui/Overlay.module.css` | `--tally-surface: var(--color-sheet)` on `.sheet` and `.confirm` |
| `src/store/breakDraftStore.ts` (new) | In memory: `startBreakDraft(entryId)`, `patchBreakDraft`, `clearBreakDraft` |
| `src/store/selectors.ts` | `usePlan(id)`, `useLivePlan(entryId)`, `usePlanSummaries()` (for Bản thân and B0) |
| `src/store/uiStore.ts` | `setPlanStarted(entryId)` focus target. `justEndedPlanId` |
| `src/store/persistence.ts` | `UPDATE_TOAST_BLOCKED` gains `'#/break/new/'` |
| `src/app/routes.ts` | `paths.breakPick`, `paths.breakNew(entryId, step)`, `paths.breakPlan(id)`, `paths.breakEdit(id, part)`, `paths.breakReflect(id)`, `paths.breakContract(id)` |
| `src/app/App.tsx` | Switch entries for `/break/pick`, `/break/new/…`, `/break/:id/edit/:part`, `/break/:id/reflect` and `/break/:id/contract`. The TodayScreen branch matches `/break/:id` when `id !== 'pick'` |

**Today and scorecard**

| File | Change |
|---|---|
| `src/features/today/EntryRow.tsx` and `EntryRow.module.css` | Plan mode: the label opens the plan; a card with the status line, the "Vừa tránh được" button, and the Line Q `planLine` button and checkbox (ink accent); focus after a task tick, and the focus target after a start |
| `src/features/today/planLines.ts` (new) and its test | Pure selection of row text and state |
| `src/features/today/TodayScreen.tsx` | Sheet kind `break` |
| `src/features/scorecard/EntrySheet.tsx` and `.module.css` | Secondary start button and helper, live block, history link, and the delete toast when a plan is ended |
| `src/features/scorecard/ReanchorDialog.tsx` | Leaves out entries with a live plan |

**New `features/break` folder**

| File | Content |
|---|---|
| `start.ts` | `useStartBreak(entryId)`, `useStartReplacement(planId)` |
| `guards.ts` | Mount-time guards for the wizard and B2–B4 |
| `BreakWizard.tsx` | Wizard frame, with the `leaving` ref |
| `StepCue.tsx`, `StepLevers.tsx`, `StepPlanReview.tsx` | The three wizard steps |
| `CueFields.tsx`, `LeverTaskFields.tsx`, `WhoFields.tsx`, `MoreFields.tsx` | Fields shared by the wizard and B2 |
| `PickScreen.tsx` | B0 |
| `PlanSheet.tsx`, `PlanToday.tsx`, `PlanLevers.tsx`, `SlipCheck.tsx`, `SlipDialog.tsx`, `ReplacementSection.tsx`, `DependentsBlock.tsx` | B1 and its sections; `levers.ts` says which levers a plan uses |
| `PlanEdit.tsx` | B2 |
| `PlanReflect.tsx` | B3 |
| `ContractCard.tsx` | B4 |
| `break.module.css` | Styles |
| `break.test.tsx`, `planWizard.test.tsx` | UI tests |

**Wizard (replacement hand-off)**

| File | Change |
|---|---|
| `src/features/wizard/StepBehavior.tsx` | Replacement lead line and chips |
| `src/features/wizard/StepReview.tsx` | Replacement line |
| `src/features/wizard/StepAnchor.tsx` | The `'breakPlan'` unavailable reason |
| `src/features/wizard/wizard.test.tsx` | Hand-off tests |

**About, identities, settings, docs**

| File | Change |
|---|---|
| `src/features/about/cards.ts` | `CARD_TOOL.bot = 'breakPick'` |
| `src/features/about/AboutCard.tsx` | Case `breakPick` → `paths.breakPick` |
| `src/features/identities/IdentitiesScreen.tsx` | Plan rows under each identity, and the "Đang bớt" group |
| `src/features/identities/identities.test.tsx` | Tests for those rows |
| `docs/SPEC.md` | Add this §13. §2: the "Inversion", "Habit contract" and "Avoidance tracking" rows become v1.1 tools pointing to §13. §3: add the break routes. §5 Flow D: point to §13 and use the start label "Bớt việc này". §7: final types and `SCHEMA_VERSION = 2`. §8.7: anchor rules. §8.11: commands. §9: `--tally-surface`. §10: the lint regex correction. §12: replace the "Bad-habit tools" line with §13.1's out-of-scope list |

Every milestone ends green on `npm run check` (types, oxlint, both Vitest projects and the copy lint).

#### Acceptance checklist (browser at 390×844, light and dark, reduced motion where noted)

**Start and wizard**
- [ ] A '+' or '=' entry sheet has no "Bớt việc này". The demo entry "Đi ngủ" ('−' bookend) has none either. On a fresh '−' entry, "Bớt việc này" is a secondary button with the helper below it, and there is no "+ Thêm thói quen sau việc này".
- [ ] No '−' row on Ngày shows a start control. Only rows with a live plan change.
- [ ] From the row to a saved plan takes 6 taps, with any number of identities. The progress bar reads "Bước 1 trên 3".
- [ ] The cue step shows "Ngay trước: …" filled from the previous entry. "Đổi" lists only earlier entries, nearest first.
- [ ] The levers step shows every suggestion as a checkbox row with no horizontal scroll. "Tiếp" with nothing ticked shows "Chọn hoặc viết ít nhất một việc.". Text typed but not added is kept when "Tiếp" or "Vì sao làm ngược bốn đòn bẩy?" is tapped. Typing "Đăng xuất sau mỗi lần dùng" shows the one-time note. "Lướt…" gets phone suggestions and "Xem YouTube…" gets video suggestions.
- [ ] On review, identity defaults to "Chưa rõ, để sau", the statement defaults to "Tôi không phải người", and its placeholder is the entry label in lowercase.
- [ ] "Đóng" after ticking a suggestion asks "Bỏ kế hoạch đang làm dở?". Browser back goes back one step. A reload on the levers step lands on the entry sheet, and one close returns to Ngày. The update toast never appears inside the wizard.
- [ ] After "Bắt đầu bớt", the user is on Ngày with the row in view, focus on its "Vừa tránh được" button, and the started toast showing. A double tap creates one plan.

**Timeline**
- [ ] The plan row shows a card with a Chì edge under the label: "Đang bớt, đã tránh {n} lần", the "Vừa tránh được" pill, then Line Q. No Mực tím is visible on the row except the focus ring, including the Line Q checkbox.
- [ ] The control looks the same before and after taps. One tap adds one stroke, updates the count, shows the toast with "Hoàn tác", and gives haptics when they are enabled. The row height does not change. The 21st tap of a day shows "Mỗi ngày ghi được tối đa 20 lần.". With an identity set, the toast names it.
- [ ] Overlapping hollow strokes read as one continuous outline on paper and inside sheets.
- [ ] With reduced motion, the new stroke fades in and nothing moves.
- [ ] "Tay trái" moves the avoidance control to the time column, like habit checks.
- [ ] The label of a plan row opens the plan sheet. "Sửa việc này" on the sheet opens the entry sheet.
- [ ] Demo P1's row shows "Đến lúc nhìn lại kế hoạch này". Demo P2's row shows "Kế hoạch cần chỉnh một chút" on one line. Neither uses amber or red.
- [ ] A plan entry never folds into "{n} việc khác".
- [ ] A screen reader reads the label as "…, đánh giá: đi ngược, đang bớt" and the control as "Vừa tránh được: …" with its hint, and announces the toast once after a tap.

**Plan sheet, slips, check, review**
- [ ] "Hôm nay lỡ làm" opens "Đã ghi. Tín hiệu lúc đó là gì?" without opening the keyboard, and a feeling chip fills the note. The pile and total are unchanged afterwards. A second slip on the same day edits the note instead of adding one.
- [ ] Slips on two days with an avoidance between them do not open the check.
- [ ] On P2, the check block reads "Kế hoạch này cần chỉnh một chút" and lists the pending task, both slip notes, the four levers and "Hoặc thêm một thói quen thay thế". Each lever opens its edit screen. "Để sau" hides the block until a new slip.
- [ ] On P1, "Nhìn lại" opens "Một tuần với kế hoạch này" with the count since the start, live task checkboxes, and only the levers P1 uses. "Giữ nguyên kế hoạch" saves, and the row's review line disappears. A lever button saves and opens that edit screen. The footer button never changes.
- [ ] "Để sau" on the review block moves the review a week ahead and shows the toast.
- [ ] "Gần như không còn" shows the end note, which says to keep the changes.
- [ ] "Kết thúc kế hoạch" returns the row to a plain entry. The entry sheet then shows "Kế hoạch trước: đã tránh {n} lần". When the entry anchors a habit, the ended sheet offers "Chuyển", which moves the habit after the entry above.
- [ ] Deleting an entry with a plan shows the combined toast without a confirm, and "Hoàn tác" restores the entry and the plan.

**Contract and replacement**
- [ ] On P2, "Tạo thẻ cam kết" shows the text card with a start date. "Chia sẻ" opens the system share sheet, and without Web Share the clipboard toast appears. Nothing is sent by the app and no network request happens. The partner's name appears nowhere except the card and the Kém thỏa mãn hơn row.
- [ ] "Thêm thói quen thay thế" opens the habit wizard anchored after the cue entry, never after the '−' entry. The behavior suggestions match the need, or the feelings when no need is set.
- [ ] After "Bắt đầu", the new habit plays the insertion moment, and the plan sheet lists it under "Thói quen thay thế".
- [ ] In the anchor picker, an entry with a live plan is greyed out with "Bạn đang bớt “…”, nên việc mới không gắn sau nó."

**Other entry points, data, quality**
- [ ] Bản thân lists "Bớt: …" rows under the right identity, plus an "Đang bớt" group for plans without one.
- [ ] The About card "Bớt một thói quen" has "Chọn việc muốn bớt", which opens a full screen listing the '−' entries. Back from wizard step 1 returns to that list.
- [ ] Loading a v1 document writes a `premigrate` backup and changes nothing on screen. A v1.1 backup imported into the v1.0 build shows "Bản sao lưu này được tạo bởi phiên bản mới hơn…". A v1.0 tab left open goes read-only after the v1.1 tab saves.
- [ ] Every new target is at least 44px, and the control is 48px. axe passes on B0–B4 and the wizard in both themes. Focus rings are visible, with the double ring on violet buttons.
- [ ] `npm run test:run` passes the copy lint. No new string contains " — ", " · ", %, an all-caps word, "Thoả", "Xoá", "Huỷ" or "khoẻ".
- [ ] At 320px width there is no horizontal scroll, and the chip rows wrap, at most two lines, then "+n".

---

### Rejected review points

- **ux-fit 11: today's count drawn inside the AvoidControl.** Rejected in favour of behavior 4. A control that changes after the first tap of the day becomes a daily done/not-done box, and an untouched one reads as "not done today" by evening. That is the banned daily question in a different shape. The "+" glyph from ux-fit 11 is kept as the constant shape, because it says "add" better than a vertical stroke, which looks like a tally mark. Today's count lives in the description and on the sheet.
- **ux-fit 19 and 30: copy for the two-slips line and check ("Lỡ hai lần liền. Xem lại kế hoạch", "Đã lỡ hai lần liền…").** Rejected in favour of behavior 5. It puts the miss on the main day view, while "Kế hoạch cần chỉnh một chút" puts the problem on the plan and is shorter. The ordering part of ux-fit 19 (check, then task, then review) is accepted.
- **ux-fit 21: a second "≤ 7 days between slips" condition.** Not adopted as a separate rule. Behavior 1's walk over consecutive scheduled days, limited to 14 days, already covers it: any scheduled day between two slips breaks the run. The requested test is still added as "slip, quiet ×3, slip → 1".
- **ux-fit 18: no preselected identity, with only 1 identity.** Accepted for every case, including a single identity. A plan for a bad habit filed under the wrong identity is worse than one with no identity, and choosing one costs a single tap on the review screen.
- **behavior 2: an interrupting `looksRecurring` prompt with `Viết lại` / `Giữ nguyên`.** Reduced to a non-blocking inline note. The levers screen keeps zero interruptions, and the user can still add the text.
- **ux-fit 10: drop the `decorative` prop and keep `role="img"`.** Accepted for the row strip. The `decorative` prop is not added, since no surface needs it now.
---

## 14. v1.2: Nhìn lại (tuần, Scorecard, Goldilocks)

This section is the build spec for v1.2. Where it conflicts with §0–§13, this section wins. §14.8 lists every place in the spec that has to change. Anything this section does not mention stays as it is in v1.1.

---

### 14.1 Scope and principles

**What v1.2 ships**

1. **Nhìn lại tuần (weekly review).** One full screen, R1 (`#/review/:week`), covering one Monday-to-Sunday week. It shows, in this order:
   - last week's "Tuần tới bạn muốn thử chỉnh gì?" note, when there is one;
   - the existing backfill rows for days in that week that have not been answered;
   - **Tuần qua**: one block per identity, made of the identity sentence (it opens its editor), a strip of the strokes added that week, the cumulative count, and under it that identity's habits, each described in at most two plain sentences. When a habit has `Tăng cường độ` or `Giảm cường độ` advice right now, a button opens that dialog without leaving R1;
   - **Đang bớt**: each live break plan's week, given as avoidances (only when there were any), slip cue notes, and a pointer when the plan needs a check or review;
   - **Ngày bình thường**: when one is due, an offer to re-tell and re-rate the day;
   - three optional one-line notes.

   It closes with `Xong`. The target is about a minute.
2. **Kể lại ngày bình thường (Scorecard re-run).** This has three steps:
   - S1 re-tells the day, using the list pass in `rerun` mode;
   - S2 re-rates every entry, using the rate pass in `rerun` mode. The current rating is checked. `Bỏ qua` keeps it, and `Giữ phần còn lại` ends the pass early;
   - S3 shows what changed against the previous run: ratings that changed, entries that are new, entries that are gone, how many stayed the same, habits that were built or retired in between, and plans that were started in between.

   Each finished re-run is stored as a `ScorecardRun` snapshot. Existing v2 users get a baseline snapshot from the migration.
3. **Cảm giác vừa sức (Goldilocks feel rating).** A check-off on the Ngày row can turn the toast into "Đã ghi: {action}. Hôm nay bạn thấy cường độ này thế nào?" with three choices: `Nhẹ quá`, `Vừa sức` and `Nặng quá`.
   - It asks at most once a week per habit and at most once a day across all habits. It never asks in a habit's first 7 days. It asks again on the first check-off after a level change.
   - The same control can be opened from the habit sheet's "Hôm nay".
   - One "Nặng quá" adds a shrink line to Mức. Two "Nhẹ quá" in a row change only the wording of the upgrade offer that v1 already makes. "Nhẹ quá" combined with misses points to the cue, not to the difficulty. Nothing ever changes automatically.

**The single most important user outcome**

| Feature | Outcome |
|---|---|
| Weekly review | Once a week, on one screen, the user sees the votes each identity gained, which habit needs a lighter version right now, and what they meant to try last week. They may write one line for next week, and it takes under a minute. |
| Scorecard re-run | The user sees their ordinary day as it is now, next to how it was. Every rating that changed is named, as is every entry that joined or left the day, and the habits they built show up as part of the day. It is awareness, never a score. |
| Feel rating | A habit that feels too heavy gets a shrink line before it is missed twice. A habit that feels too light keeps the v1 gate and gets gentler wording that says boredom is normal. A habit that feels light but is still being missed is pointed at its cue. |

**Principles (binding)**

- **Reflection, not a report card.** The app never shows a total for the week, an "n of m" for the week, a grade, a percentage, a week-over-week delta, a best week or a chart. A past week reopens with only what the user wrote. S3 never puts a before count next to an after count.
- **Rolling counts are never "phiếu" (§0 #6).** R1 shows the week's strokes as a strip and labels only the cumulative count as "phiếu".
- **Every tap is optional except the one that closes.** R1 has one primary button, `Xong`, which records the review. Nothing on R1 is required.
- **Offered, never pushed.** There are no notifications, badges, dots or tab marks. The Ngày offer appears in the foot of Ngày only from 17:00 on Sunday and all day Monday (logical days). `Để sau`, or leaving R1 without saving, hides the offer for that week. Skipped weeks never pile up (§14.2).
- **Hold identities loosely.** Each identity sentence on R1 is a row that opens its editor. One note under the section says that a "Tôi là người…" sentence can change.
- **Scorecard without judgement.** S3 uses Mực and Chì only for entries, with no green and no red, and puts changes in one neutral group, "Đánh giá đã đổi". It closes with "Không có thay đổi nào là đúng hay sai…". Only built habits use Mực tím (§1 color rule).
- **Goldilocks is advice, not automation.** A feel rating never changes a level. It only changes which line and button appear in Mức. `Giảm cường độ` is always available.
- **Standardize before you optimize.** A feel rating never makes an upgrade eligible sooner. "Nhẹ quá" only rewords the offer v1 already makes (12 of 14 counted days, 21 days on the level). The two-minute version is meant to feel light, and the copy says so.
- **Never miss twice wins.** While a habit is `missedTwice`, the amber block is the only advice. There is no advice line and no `Tăng cường độ` (this is a v1 change). The fact line "Gần đây bạn thấy cường độ này…" stays.
- **Confirm before you reflect.** R1 puts the unanswered backfill rows for its week above the habits, so the user answers before reading.

**How the three features connect**

```
check-off (Ngày row) ──► toast choices ──► CheckIn.feel ──► HabitStats.feel ──► advice ──► Mức (sheet)
                                                                                 │
                                                                                 ▼
plan events (avoided / slip cueNote) ──► weekSummary ──► R1 Nhìn lại tuần ◄─ advice buttons (dialogs over R1)
weeklyReviews[week − 7].next ─────────────────┘            │ rerunDue (latest run ≥ 28 days old, or none)
                                                           ▼
                                   S1 list ─► S2 rate ─► ScorecardRun ─► S3 diff
```

- A habit row on R1 opens the habit sheet. When the habit's current advice is upgrade or shrink, R1 also shows that button, which opens the existing `UpgradeDialog` or `ShrinkDialog` over R1.
- A plan row on R1 opens B3 directly when a plan review is due, and the plan sheet B1 otherwise.
- R1 offers the re-run when there is no run yet or the latest run is at least 28 days old.

**Decision on charts.** §13.1 deferred "charts of slips by feeling or time" to v1.2, and §12 bans charts and any compounding math on user data. **The ban stands, and v1.2 ships no chart, sparkline or trend of any kind.** The deferred item is closed as "out", for three reasons:
- **There is no data to chart.** A slip `PlanEvent` stores only its date and `cueNote`, and has no feeling of its own. The feelings live once on the plan.
- **R1 already carries the reflection in words.** The plan row quotes up to three of the week's slip cue notes, newest first, which is the part of "slips by time or feeling" that helps someone change a cue.
- **A chart of a few weekly numbers adds nothing a sentence cannot say,** and it invites the grading the Scorecard must avoid.

**What stays out, and why**

| Out | Reason |
|---|---|
| Charts, sparklines, trends of votes, slips or feel | See the decision above |
| Weekly totals in text ("Tuần này thêm 13 phiếu"), "n trong 7" per habit, week-over-week comparison, "tuần tốt nhất" | Each turns a week into a number to beat. 7/7 becomes a weekly streak. Votes only add up (§8.6) |
| Past weeks with their numbers | Stepping through stored weeks becomes a grade history. Only the user's notes are kept |
| Before and after rating counts on S3 | A total-score diff. The changed rows already name each change |
| The previous rating shown on S2 | It anchors the re-rating. The old rating appears only on S3 |
| Slip counts on R1 | Avoidance is tracked and the bad act is not (§13). Cue notes are the useful part |
| A backlog of unreviewed weeks, or "Bạn đã bỏ lỡ…" | Reflection is about now. A backlog turns it into homework |
| Required questions, or a multi-step review | The one-minute target |
| Values check-in ("Giá trị của tôi") | It is its own exercise and would double the review. The identity rows cover holding identities loosely |
| Plateau card in context | It stays an About card (`cham`). Inside a review it would read as consolation |
| A feel question on every check-off, on day 1, or more than once a day | It would turn the reward moment into a daily form, and day-1 answers are predictably "Nhẹ quá" |
| Feel for past days, backfill rows, bonus days, plans or avoidances | Feel is reported in the moment, about the bar just done. An avoidance has no difficulty level |
| A shorter upgrade gate from "Nhẹ quá" | Standardize before you optimize |
| Automatic level changes from feel | The user decides. The app only reorders advice |
| Reminders or notifications for the review or the re-run | Platform rule (§12) |
| Re-run diff of times, places or schedules | Ratings and membership answer "what is my day doing to me". Times belong to Sửa ngày |
| Restoring, editing or deleting a past run | Runs are history. Import already replaces everything |
| A Cài đặt row for the re-run | It would sit next to `Sửa ngày bình thường` with nearly the same name. Bản thân and R1 cover it |
| Sharing the review | There is no network, and the review is private |
| Decisive-moment stars, "Thử nghiệm" tag, social-norm field, templates, per-place view | Still in §12 Refinements, unchanged |

---

### 14.2 Entry points and routes

**The week**

- A week runs **Monday to Sunday** in logical days (`settings.dayStartMin`), which matches the habit sheet calendar (T2 … CN) and `mondayIndex`. A week is identified by its Monday `DateKey`.
- **The review week** (`reviewWeek(today)`) depends on the logical day:
  - from Monday to Saturday it is **last week**;
  - on Sunday it is **this week**, ending today.

  Today counts only when it is done, as everywhere else (today is never a miss). At 00:40 on a calendar Monday with `dayStartMin` 04:00 the logical day is still Sunday, so the review week is the week ending "today".
- **Mid-week.** On Tuesday to Saturday, "the review" still means last week. R1 never shows a week that is still running, except on that week's own Sunday.
- **First week.** A week is reviewable only when a non-retired habit or a live plan has `startDate ≤` that week's Friday, which gives at least 3 days of data. Before that:
  - Ngày shows no offer;
  - Bản thân shows no top row;
  - the About tool is hidden;
  - `#/review` redirects to Bản thân with the toast "Khi thói quen đầu tiên đã có vài ngày, bạn sẽ nhìn lại tuần ở đây."
- **Window.** Week W can be reviewed from Sunday of W through Saturday of W+1 (while `reviewWeek(today) === W`). After that, an unsaved week is gone, with no backlog and no mention. Only an R1 already open on W can still save it on the logical Sunday that follows (`recordWeeklyReview` also accepts `reviewWeek(today − 1)`), so a note typed after the Saturday-to-Sunday rollover is kept. Nothing opens W again on that Sunday. A saved week with at least one note stays in "Các lần trước" and reopens in notes mode.

**How the review is offered (Ngày)**

- **Placement.** The offer is a `Banner` (tone neutral, not live) in the **foot of Ngày**, after `Thêm thói quen mới` and before the backup reminder row. `useScrollOnOpen` scrolls the screen to the next habit or the now line, so a block above the timeline would be off screen at the hour this offer is meant for. The blocks above the timeline do not change from v1.1.
- **Text.**
  - On Sunday: "Tuần này sắp qua. Bạn có thể dành khoảng một phút để nhìn lại."
  - On Monday: "Một tuần đã qua. Bạn có thể dành khoảng một phút để nhìn lại."
- **Actions.** The actions are `Nhìn lại tuần` and `Để sau`.
  - `Để sau` has the accessible name "Để sau, nhìn lại tuần", because the backup reminder below it also has a `Để sau`.
  - `BannerAction` gains an optional `ariaLabel`.
- **Visibility.** The offer shows only when `reviewOffered(data, today, nowMin)` is true, which requires all of the following:
  - onboarding is done;
  - the day is either a logical Sunday with `dayRel(nowMin) ≥ dayRel(17:00)`, or a logical Monday at any time;
  - the review week is reviewable;
  - no review is saved for that week;
  - `progress.reviewDismissedWeek` is not that week.

  `nowMin` comes from the minute clock TodayScreen already uses for the now line.
- **`Để sau`** runs `dismissWeeklyReview({ week })` and shows the toast "Bạn vẫn có thể nhìn lại trong Bản thân." Focus moves to `Thêm thói quen mới`.
- **Opening and leaving R1 without `Xong`.** In full mode, if no review is saved, R1 runs `dismissWeeklyReview` for its week when it mounts, and again when it unmounts. Both runs go through `attempt()`, so a DomainError in an effect never reaches the ErrorBoundary. The run on mount covers an app that is swiped away or killed with R1 on screen, where no unmount happens. It is applied with `keepOnUndo`, so a check-off toast's `Hoàn tác` still on screen keeps its snapshot, and the dismissal is made on that snapshot too. That `Hoàn tác` takes back the check-off but never the look, also when it is tapped on Ngày after R1 has gone. Once the user has looked, the offer does not come back. Bản thân still has the review.

**Where each feature is found later**

| Feature | Start | Found later |
|---|---|---|
| Weekly review | The Ngày foot offer (Sunday from 17:00, Monday); Bản thân top row "Nhìn lại tuần" (while the review week is reviewable and unsaved); About card `nhin-lai` → `Nhìn lại tuần` | Bản thân "Nhìn lại" › "Các lần trước" lists saved weeks that have a note. Each opens R1 in notes mode, or in full mode when it is the current review week |
| Scorecard re-run | R1 "Ngày bình thường" (when due); Bản thân "Nhìn lại" › "Kể lại ngày bình thường" | "Các lần trước" lists every run that has a predecessor. Each opens S3. The baseline is never a row |
| Feel rating | The check-off toast on a Ngày row, when due | Habit sheet "Hôm nay" (done) › `Ghi cảm giác về cường độ này`; the Mức advice line or "Gần đây bạn thấy cường độ này…" |

The toast from the habit sheet's own `Đã làm` never carries choices. The sheet opens its feel group expanded instead.

**Route table** (hash routes, no query strings, full screens without the tab bar)

| Route | Screen | Guard (checked once on mount, `unknownAtOpen` pattern, every redirect uses `replace`) |
|---|---|---|
| `#/review` | Redirect only | `canOpenReview(data, reviewWeek(today), today)` → `#/review/:week`. Otherwise → `/identities` with the `notYet` toast |
| `#/review/:week` | R1 Nhìn lại tuần | `:week` is not a Monday `DateKey`, or `!canOpenReview(data, week, today)` → `/identities`, with no toast |
| `#/scorecard/again` | S1 (ListPass `rerun`) | The global onboarding guard |
| `#/scorecard/again/rate` | S2 (RatePass `rerun`) | No non-bookend entry → `/scorecard/again` |
| `#/scorecard/runs/:id` | S3 | Unknown run → `/identities` |

- All five are `Route`s inside the Switch in `App.tsx`. None of them matches the TodayScreen pre-check (`/`, `/suggest`, `/entry/:id`, `/habit/:id`, `/break/:id`).
- `UPDATE_TOAST_BLOCKED` in `store/persistence.ts` gains `'#/review/'` and `'#/scorecard/again'`. The prefix match also covers `/rate`. A reload can then never drop typed notes or a pass that is half done.

**History contract**

- **R1.**
  - Every opener calls `useOpenReview(week)` (`features/review/start.ts`), which pushes R1 with `state: { reviewBase: depthNow() }`.
  - `Xong` sets the `leaving` ref, runs `recordWeeklyReview` with all three fields, shows the `saved` toast (or `notSaved` when the save is refused) and calls `back(paths.identities)`.
  - `‹ Quay lại` calls `back(paths.identities)`. Notes were already saved on blur.
- **Pushes from R1.** Before any push (habit sheet, plan sheet, B3, identity screen), R1 writes `reviewScroll` (its `scrollY`) into its own history entry with a replace, using the `reflectAnswers` pattern from `PlanReflect.tsx`. On mount it restores that scroll, so back lands where the user was.
- **Dialogs over R1.** The advice buttons open `UpgradeDialog` or `ShrinkDialog` from `features/habit/dialogs.tsx` over R1. They push nothing.
- **R1 → re-run.**
  - `Kể lại ngày bình thường` sets `leaving` and runs `recordWeeklyReview` with the notes so far, which counts as reviewed.
  - It then **pushes** S1 with `state: { rerunBase: navState().reviewBase }`. S1's `‹ Quay lại` returns to R1. A deep-linked R1 has no `reviewBase` and passes no base, so the re-run treats it as having no opener (see S3 `Xong`). `#/review` hands R1 the depth below it as `reviewBase`, or none when it was itself the deep link.
- **Re-run from Bản thân.** `useStartRerun()` (`features/scorecard/rerun.ts`) pushes S1 with `state: { rerunBase: depthNow() }`.
- **S1 → S2.** S1's `Tiếp` pushes S2 and carries `rerunBase`.
- **S2 finish.** The finish, or `Giữ phần còn lại`, runs `recordScorecardRun` and reads `id = latestRun(next).id`, because a same-day replace keeps the old id. It then runs `unwind(rerunBase, () => go(paths.scorecardRun(id), { state: { fromRerun: true, rerunBase } }))`.
- **S3 `Xong`** (and `‹ Quay lại`) calls `back(paths.identities)` in every case.
  - After a re-run, S2's hand-off has pushed S3 right above `rerunBase`, so one step back lands there: Bản thân, or wherever R1 was opened from. It never lands on R1, S1 or S2. A `rerunBase` of 0 is a real opener (Ngày opened at depth 0), not a deep link.
  - With no base (a deep-linked S1, S2 or R1), the hand-off unwinds to depth 0 and **replaces** that first flow screen with S3. `Xong` then finds no history and replaces S3 with `/identities`.
  - From the history list, S3 is pushed over Bản thân, so the same call returns there.
- **No drafts.** S1 and S2 edit the live entries, exactly like Sửa ngày. Leaving midway keeps those edits and records no run. There is no in-memory re-run state, so a reload loses nothing.

---

### 14.3 Data model

**Final types** (`src/domain/types.ts`)

```ts
// ---------- v1.2: feel (Goldilocks) ----------
export type Feel = 'light' | 'right' | 'heavy';   // Nhẹ quá / Vừa sức / Nặng quá

export type CheckIn =
  | (CheckInBase & { status: 'done'; size: DoneSize; feel?: Feel; feelAsked?: true })
  | (CheckInBase & { status: 'skipped'; reason: SkipReason })
  | (CheckInBase & { status: 'missed' });
// feelAsked: the check-off toast (or the sheet's own Đã làm) asked about this day. It lives on the
// check-in so that undo of the check-off removes it with the check-in.

// ---------- v1.2: weekly review ----------
export interface WeeklyReview {
  week: DateKey;          // Monday of the reviewed week (logical days); also the record key
  at: ISODateTime;        // last saved
  helped?: string;        // "Điều gì đã giúp bạn trong tuần qua?"
  hard?: string;          // "Điều gì làm bạn thấy khó?"
  next?: string;          // "Tuần tới bạn muốn thử chỉnh gì?"
}

// ---------- v1.2: Scorecard runs ----------
export interface ScorecardRunEntry {
  id: Id;                 // the ScorecardEntry id at the time
  label: string;
  rating: Rating | null;
  role?: 'wake' | 'sleep';
}
export interface ScorecardRun {
  id: Id;
  kind: 'baseline' | 'rerun';   // 'baseline' = the first run in the document
  on: DateKey;                  // logical day it was recorded
  at: ISODateTime;
  entries: ScorecardRunEntry[]; // non-archived entries in day order, bookends included; never empty
}

// ---------- changed ----------
export interface Progress {
  // …v1.1 fields unchanged…
  reviewDismissedWeek?: DateKey;   // "Để sau" on the Ngày offer, or R1 opened or left unsaved
  feelAskedOn?: DateKey;           // the logical day of the last feel ask (logDay with askFeel): one ask a day across habits
}

export const SCHEMA_VERSION = 3 as const;

export interface AppData {
  // …v1.1 fields unchanged…
  weeklyReviews: Record<DateKey, WeeklyReview>;
  scorecardRuns: Record<Id, ScorecardRun>;
}

// ---------- derived (never persisted) ----------
export type LevelAdvice =
  | { kind: 'upgrade'; reason: 'steady' | 'light'; done: number; window: number }
  | { kind: 'shrink' }
  | { kind: 'cue' };

export interface HabitStats {
  // …v1 fields unchanged, except:
  upgrade: { eligible: boolean; done: number; window: number; daysOnLevel: number; considered: number };
  feel: { recent: Feel[]; signal?: 'light' | 'heavy' };   // recent: newest first, at most 3
  advice: LevelAdvice | null;
}

export interface HabitWeek {
  state: 'counted' | 'noSchedule' | 'paused';
  done: number;           // scheduled done days in range (today only when done)
  considered: number;     // done + missed + implicitMiss
  unconfirmed: number;
  skipped: number;        // scheduled days in range logged as a rest day, today included
  recoveries: number;     // done days in range whose previous considered day was a miss
}

export interface WeekHabitRow {
  habit: Habit;
  week: HabitWeek;
  rhythm: HabitStats['rhythm']['state'];   // current state, not the week's
  advice: LevelAdvice | null;              // current advice
}

export interface WeekSummary {
  week: DateKey; from: DateKey; to: DateKey; includesToday: boolean;
  lastNext?: string;                        // weeklyReviews[week − 7]?.next
  pending: { habitId: Id; date: DateKey }[];// pendingConfirmations within [from, to]
  identities: {
    identity: Identity;
    total: number;                          // votes(), cumulative
    added: number;                          // = strokes.length
    strokes: VoteStroke[];                  // this week's strokes only
    habits: WeekHabitRow[];                 // habitsInDayOrder
  }[];
  plans: { plan: BreakPlan; entry: ScorecardEntry; avoided: number; notes: string[];
           logged: boolean;   // some event dated in range; never a count
           reviewDue: boolean; checkDue: boolean }[];
  rerunDue: boolean;
  lastRun?: ScorecardRun;
}

export interface RunDiffRow {
  id: Id; label: string; previousLabel?: string;
  from: Rating | null; to: Rating | null;
  plan?: 'live' | 'ended';
}
export interface RunDiff {
  first: boolean;                     // no previous run
  changed: RunDiffRow[];              // paired, rating differs; next's day order
  added: RunDiffRow[];                // from: null; next's order
  gone: RunDiffRow[];                 // to: null; prev's order
  unchanged: number;
  after: RatingCounts;                // shown only when first
  habitsAdded: { id: Id; text: string }[];
  habitsRetired: { id: Id; text: string }[];
  plansStarted: { id: Id; label: string }[];
}
```

**Schema version: bump to 3, with `MIGRATIONS[1]`.** The reason is the same as in v1.1 (§13.3). A v1.1 tab or service worker validates by rebuilding from the keys it knows, so on its next save it would silently drop `weeklyReviews`, `scorecardRuns`, `CheckIn.feel` and `CheckIn.feelAsked`. With `schemaVersion: 3`:
- an old tab hits `SCHEMA_NEWER` and goes read-only;
- an old app that imports a v1.2 file shows "Bản sao lưu này được tạo bởi phiên bản mới hơn…".

The rest follows §13.3:
- the `premigrate` snapshot and the one-rev-higher store work as there;
- a demo stored by v1.1 is rebuilt, not migrated;
- `BackupFile.format` stays 1.

**What an existing v2 user gets: a baseline run** that captures the day as it was last saved before v1.2 first opened.

```ts
// migrations.ts: MIGRATIONS[1], v2 -> v3. Tolerant of shape; the validator rejects what is malformed.
export const BASELINE_RUN_ID = 'baseline';
(prev) => {
  const o = prev as Record<string, unknown>;
  return { ...o, schemaVersion: 3, weeklyReviews: {}, scorecardRuns: baselineRuns(o) };
}

function baselineRuns(o: Record<string, unknown>): Record<string, unknown> {
  const progress = isObj(o.progress) ? o.progress : {};
  if (progress.onboardingStep !== 'done' || !isObj(o.entries) || typeof o.updatedAt !== 'string') return {};
  const live = Object.values(o.entries)
    .filter((e): e is Record<string, unknown> =>
      isObj(e) && typeof e.id === 'string' && typeof e.label === 'string' && typeof e.order === 'number' && e.archivedAt === undefined)
    .sort((a, b) => (a.order as number) - (b.order as number) || cmp(a.createdAt, b.createdAt) || cmp(a.id, b.id));
  if (!live.some((e) => e.role === undefined)) return {};
  const tz = newestCheckInOffset(o.checkIns) ?? 0;   // tzOffsetMin of the check-in with the newest loggedAt, else UTC
  const dayStart = isObj(o.settings) && typeof o.settings.dayStartMin === 'number' ? o.settings.dayStartMin : 240;
  const on = logicalDateOf(o.updatedAt, tz, dayStart);
  if (!on) return {};
  return {
    [BASELINE_RUN_ID]: {
      id: BASELINE_RUN_ID, kind: 'baseline', on, at: o.updatedAt,
      entries: live.map((e) => ({
        id: e.id, label: e.label,
        rating: e.rating === '+' || e.rating === '-' || e.rating === '=' ? e.rating : null,
        ...(e.role === 'wake' || e.role === 'sleep' ? { role: e.role } : {}),
      })),
    },
  };
}
```

- `at` is `updatedAt`, not `ratedAt`. The entries reflect the last save, and dating them at onboarding would misattribute later Sửa ngày edits.
- A user who was still in onboarding gets no baseline from the migration. In v1.2, `completeOnboarding` records the first run (`kind: 'baseline'`, `on = today`) when no run exists and a non-bookend entry exists.
- A document with no run still works. Its first re-run becomes the baseline, and S3 shows the first-run view.

**Validation and repair** (`validation.ts`)

- **`checkIn()`.** On a done check-in:
  - `feel` is read as `oneOf(['light','right','heavy'])` when present, and an unknown value gives INVALID_INPUT;
  - `feelAsked` is kept only when it is `true`, and any other value is dropped.

  Other statuses never read either field. Repair drops them when present.
- **`progress()`.** `reviewDismissedWeek` is an optional `dateKey`. `feelAskedOn` is kept only when it is a `dateKey`, and any other value is dropped (like `feelAsked`).
- **`weeklyReview(v, path, key)`.**
  - `week` is a `dateKey` and must equal the key, otherwise INVALID_INPUT.
  - `at` is an `isoTime`.
  - The three texts are trimmed and capped at 200 characters, and empty ones are dropped.
  - Repair drops a review whose `week` is not a Monday.
- **`scorecardRun(v, path, key)`.**
  - `id` must equal the key. `kind` is `oneOf`, `on` is a `dateKey` and `at` is an `isoTime`.
  - Each entry needs `id` and `label` strings, a `rating` that is `oneOf` or null, and an optional `role`.
  - Repair: when entry ids repeat, the first is kept. A run left with no entries is dropped.
  - Entries may name ids that no longer exist, because runs are history.
- **`validateAppData`.** `weeklyReviews` and `scorecardRuns` default to `{}` when absent.

**Export and import.** Both new records travel inside `AppData`, so `makeBackup` and `parseBackup` do not change. A v2 backup imported into v1.2 migrates, with a baseline built from that file. `backupSummary` and the import preview line do not change.

**Fixtures**

- `emptyData`, `__fixtures__/builders.ts` and `testFactories.ts` move to `schemaVersion: 3`, with `weeklyReviews: {}` and `scorecardRuns: {}`.
- A new `__fixtures__/v3.sample.json` holds:
  - two done check-ins with `feel`, one of them also with `feelAsked`;
  - one `WeeklyReview` with all three notes;
  - a baseline run and a re-run.

**Demo seed additions** (`seed.ts`). Ids are drawn **after** every existing draw, in this order: R0, the gone entry's id, R1. Existing ids do not move. The anchors are `firstDay = today − 41` and `w = addDays(reviewWeek(today), −7)`.

| Item | Content | State to hold (every `today`) |
|---|---|---|
| Feel H1 | `feel: 'light'` on the done check-ins at counted days 2 and 9 (today−2, today−9), `'right'` at day 16 | `recent` [light, light, right], `signal 'light'`, `advice { upgrade, reason 'light' }` (H1 is upgrade-eligible on its `start` level), so Mức shows `adviceLightStart`. `feelAskDue` is false |
| Feel H3 | `'heavy'` at counted days 2 and 6 | `advice { shrink }`, rhythm stays `missedOnce`, `feelAskDue` false |
| Feel H5 | `'right'` at counted day 9 | `feelAskDue` true (started today−10, no feel in the last 7 days) |
| Feel H4 | none | `advice null` (missedTwice). `feelAskDue` true on T2–T6, false on T7 and CN (weekdays habit) |
| Run R0 | `kind 'baseline'`, `on = firstDay`, `at = iso(firstDay, '00:30')` (= `progress.ratedAt`). Its entries are the 20 seed rows **without** row 16 "Về đến nhà", **plus** "Xem điện thoại lúc ăn sáng" ('−', the gone id) after row 5. Rows 17 "Ăn tối" and 19 "Lên giường" are rated '=' | 5 +, 5 −, 10 = |
| Run R1 | `kind 'rerun'`, `on = today−30`, `at = localIso(today−30, hm(20))`, with the current 20 rows and ratings | 7 +, 4 −, 9 =. Diff R0→R1: changed Ăn tối and Lên giường (= → +); added Về đến nhà; gone Xem điện thoại lúc ăn sáng; unchanged 17; habitsAdded H1 and H4. `rerunDue` is true |
| Review | `weeklyReviews[w]` = `{ week: w, at: localIso(addDays(w, 6), hm(21)), helped: 'Để sách sẵn trên bàn ăn từ tối', hard: 'Hai tối về muộn, quên giãn cơ', next: 'Giãn cơ ngay khi thay quần áo' }` | Listed under "Các lần trước"; R1 of the current week shows "Tuần trước bạn định thử: “Giãn cơ ngay khi thay quần áo”". The current review week has no record |

Also correct §6's Scorecard totals to 4 +, 4 −, 8 =, which is what `seed.test.ts` already asserts.

---

### 14.4 Screens

The §4 rules apply:
- the 430px column, a 52px primary, and a disabled primary that says what is missing;
- 44px targets, sentence case, and focus on each screen's `<h1>`.

The screens reuse `Screen`, `StepHeader`, `PinnedFooter`, `RowButton`, `SectionHeading`, `Banner`, `Button`, `Field`, `TextInput`, `Tally` and `Dialog`.
- The scorecard steps reuse `ListPass` and `RatePass`.
- R1 reuses `BackfillBlock`, `UpgradeDialog` and `ShrinkDialog`.
- The patterns come from B3 (`leaving` ref, mount-time guard, state kept in history) and from `CommitFields` (`TextCommitField` in `features/scorecard/CommitFields.tsx`: save on blur, on Enter and on unmount).

#### T1 Ngày: review offer (foot)

```
│ 22:30 ●  Lên giường                       +  │  timeline (unchanged)
│                                              │
│ [          Thêm thói quen mới              ] │  foot (unchanged)
│                                              │
│ Một tuần đã qua. Bạn có thể dành khoảng một  │  Banner, Thân, no box
│ phút để nhìn lại.                            │
│ [ Nhìn lại tuần ]  Để sau                    │  BannerActions, 44px
│                                              │
│ Lần sao lưu gần nhất: …                      │  backup reminder (unchanged)
│ [ Sao lưu ra tệp ]  Để sau                   │
```

#### T1 check-off toast with choices

```
│ ┌──────────────────────────────────────────┐ │  .toast.success at the top: green, white text, ✓ icon
│ │ Đã ghi: Rót cốc nước để sẵn cạnh giường. │ │  toastText
│ │ Hôm nay bạn thấy việc này nhẹ hay nặng?  │ │
│ │ [Nhẹ quá] [Vừa sức] [Nặng quá]           │ │  .toastChoice ×3, 44px, gap 8
│ │ Làm nhiều hơn                  Hoàn tác  │ │  existing actions
│ └──────────────────────────────────────────┘ │
├──────────────────────────────────────────────┤  tab bar (the jump pill is at the top since 2026-10-24)
```

- **When it asks.** The row's check handler checks `feelAskDue(data, habit, today)` (§14.6) before logging. When it is true, the handler runs in this order:
  1. `apply(logDay, { …, askFeel: true }, { undoLabel: text })`;
  2. `showToast({ text: vi.habit.feel.toast(action), actions: [Làm nhiều hơn, Hoàn tác], choices: { habitId, date: today, onPick } })`.

  Without it, the v1 toast is unchanged. Bonus taps (`notScheduled`, `beforeStart`) and backfill rows never ask, because `feelAskDue` is false there.
- **`onPick(feel)`** runs `apply(setFeel, { habitId, date, feel }, { extendUndo: text })`. `ToastView` reads the pressed state from `appStore` (`feelOn(checkIns, habitId, date)`):
  - tapping a choice that is not pressed sets it;
  - tapping the pressed choice calls `onPick(null)`, which clears it.

  A choice **never dismisses** the toast, and the toast object is never replaced, so the timer is not restarted. The pointer hold works as in v1. The focus hold works as in v1, with one rule for choices. A choice pressed with a key or an assistive technology while it has focus (click `detail` 0) keeps the toast held until focus leaves it. That includes the choice the follow-up toast focused itself. A tap on the focused choice (`detail` 1 or more) releases the focus hold, because Chrome and Firefox (Android included) focus a tapped button, and nothing would blur it. A pick on a choice that does not have focus changes no hold. Safari and iPad never focus a tapped button, so focus on another control of the toast, such as `Hoàn tác`, still holds the toast until that control blurs. A click with `detail` 0 on a choice without focus never holds. When that check-in is no longer done, the group hides itself.
- **Group name.** The choices are a `role="group"` named `vi.habit.feel.askToast`, the toast line's own question ("Hôm nay bạn thấy việc này nhẹ hay nặng?"), so a screen reader hears the question once, in Ngày's plain words. The sheet's `FeelGroup` keeps `vi.habit.feel.ask` ("cường độ này"), because it sits under the Cường độ heading.
- **Never blocks.** The check is saved before the toast appears. Ignoring the toast leaves only `feelAsked` on the check-in.
- **Undo.** `Hoàn tác` restores the snapshot taken before the check-off, which removes the check-in, its feel and its `feelAsked`. The next check-off asks again.
- **`Làm nhiều hơn`.** It stays unlabelled as in v1 and drops the undo snapshot. Its follow-up toast carries the same `choices`, with the text `vi.habit.feel.toastMore`. `setSize` keeps `feel` and `feelAsked`. Taps after that apply unlabelled, because `extendUndo` finds no matching snapshot.
- **`dropUndoActions`** keeps a toast that has `choices`, and drops only its `Hoàn tác`.
- **Style** (`Overlay.module.css`, `.toastChoices` and `.toastChoice`).
  - The choices row is `flex: 1 0 100%`, with `gap: var(--space-2)`. It wraps (`flex-wrap: wrap`) only as a safety net, under page zoom or below 320px.
  - Each choice: `min-block-size: 44px`, `padding-inline: var(--space-2)`, `--text-meta` at 600, `--color-paper` text, a 1px border of `color-mix(in srgb, var(--color-paper) 60%, transparent)`, and `--radius-sm`.
  - Pressed: `--color-paper` fill, `--color-ink` text and the 16px check icon, 2px before the label, with `padding-inline: var(--space-1)`. A press widens the choice by 10px, not 20px.
  - No Mực tím inside the toast, because violet on Mực fails 3:1.
  - At 320px the three choices fit on one line: about 250px of the 264px content width, and about 260px with a pressed one.
- **Trade-off.** The toast grows to about 150px and can cover the tapped row's "+1 phiếu…" line for a moment. This is accepted because it happens at most once a day across all habits and at most once a week per habit, and the vote stroke stays on the row.
- **Duration.** 10s, as for any toast with actions.

#### T1b Habit sheet: Hôm nay and Mức

```
│ Hôm nay                                      │  Mục
│ Đã làm hôm nay.                              │
│ Hôm nay làm nhiều hơn   Bỏ đánh dấu          │
│ Ghi cảm giác về cường độ này                      │  text button (collapsed state)
│ ── expanded: ──                              │
│ Hôm nay bạn thấy cường độ này thế nào?            │  Phụ, Chì (group name)
│ [ Nhẹ quá ] [✓ Vừa sức ] [ Nặng quá ]        │  FeelGroup, secondary sm, 44px
│ …                                            │
│ Mức                                          │  Mục
│ Mỗi ngày: Mở sách, đọc 1 trang               │
│ Khi đã quen: Đọc sách 20 phút                │
│ Bản 2 phút vốn nhẹ là đúng ý. Bạn đã làm đều │  Phụ (advice line)
│ 14 trong 14 lần gần nhất, hơn 3 tuần rồi.    │
│ Muốn thì nâng một chút. Giữ nguyên cũng tốt. │
│ Vì sao hỏi điều này?                         │  link → #/about/vua-suc
│ [ Giảm cường độ ] [ Tăng cường độ ]           │
```

- **Hôm nay (done state only, scheduled or bonus).** The text button `Ghi cảm giác về cường độ này` reveals the `FeelGroup`.
  - The group opens expanded when today's check-in has `feel` or `feelAsked`.
  - The sheet's own `Đã làm` checks `feelAskDue`. When it is true, it logs with `askFeel: true` and opens the group expanded. Its toast carries no choices.
  - The group calls `setFeel` without a label or toast. Pressed and toggle-off work as on the toast.
  - Pending, skipped and paused states show no feel control.
  - The group has `role="group"` with `aria-label` `vi.habit.feel.ask`. Its buttons have `aria-pressed`, and they are violet secondary buttons on Giấy (allowed: they concern a built habit).
- **Mức.** The lines come from `stats.advice`, and exactly one row of this table applies:

| `advice` | Advice line | Buttons |
|---|---|---|
| `{ upgrade, reason: 'steady' }` | v1 `upgradeLine(done, window)` | `Giảm cường độ`, `Tăng cường độ` |
| `{ upgrade, reason: 'light' }` | `feel.adviceLightStart(done, window)` when `currentLevel.reason === 'start'`, else `feel.adviceLight(done, window)` | `Giảm cường độ`, `Tăng cường độ` |
| `{ shrink }` | `feel.adviceHeavy` | `Giảm cường độ` |
| `{ cue }` | `feel.adviceCue` | `Giảm cường độ`, `Đổi việc gắn vào` (`useStartReanchor`, as in the amber block) |
| `null` | none | `Giảm cường độ` |

- **Recent line.** "Gần đây bạn thấy cường độ này {counts}." shows only when `advice` is `null` and `feel.recent` is not empty. That includes the missedTwice state, where it is a plain fact.
- **"Vì sao hỏi điều này?"** shows under the advice line, or under the recent line, whenever `feel.recent` is not empty. Like every habit sheet link, its tap area is its text and at least 44px tall (`justify-self: start` in the section grid). It is not a full-width strip above the level buttons.
- **Missed twice.** `advice` is `null` while `rhythm.state === 'missedTwice'`, so `Tăng cường độ` is hidden next to the amber block. **This is a v1 change:** v1 could show both.
- **Dialogs.** The shrink and upgrade dialogs do not change. `shrinkHabit` and `levelUpHabit` also clear `feel` and `feelAsked` from that habit's check-in dated today (§14.6). A rating given just before a level change therefore never counts toward the new level and never blocks that habit's next ask, the next day. `progress.feelAskedOn` stays, so the day's one ask stays used and no other habit is asked that day.

#### R1 Nhìn lại tuần (`#/review/:week`, full mode)

The wireframe shows the demo on Monday 19/10/2026.

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ Nhìn lại tuần qua                            │  h1, Câu hỏi 28/38
│ Từ 12/10 đến 18/10.                          │  lead, Phụ
│ Tuần trước bạn định thử: “Giãn cơ ngay khi   │  Phụ, Chì (when lastNext)
│ thay quần áo”                                │
│                                              │
│ Hôm qua chưa ghi: Rót cốc nước để sẵn …      │  BackfillBlock (range-filtered,
│ [ Đã làm ] [ Nghỉ ] [ Không làm ]            │   no Để sau)
│                                              │
│ Tuần qua                                     │  Mục
│ Tôi là người đọc sách                      › │  RowButton → /identities/:id
│ ▢ ▢ ⊏                                        │  Tally strip, this week's strokes
│ Tổng cộng 74 phiếu.                          │  Phụ
│   Mở sách, đọc 1 trang                     › │  RowButton → /habit/:id
│   Đã làm 9 lần trong tuần qua.               │  sub
│   Tăng cường độ                              │  text button 44px → UpgradeDialog
│ Tôi là người giữ sức khỏe                  › │
│ ▢ ⊏                                          │
│ Tổng cộng 41 phiếu.                          │
│   Trải thảm, giãn cơ 1 động tác            › │
│   Đã làm 3 lần trong tuần qua. Hai lần theo  │  (sentence 1 is nowMissedTwice
│   lịch gần nhất đã lỡ. Mở để chọn cách làm   │   when the habit is missed twice;
│   nhẹ hơn.                                   │   see §14.7)
│   Rót cốc nước để sẵn cạnh giường          › │
│   Đã làm 6 lần trong tuần qua.               │
│ Câu “Tôi là người…” không cần giữ mãi. Thấy  │  Phụ, Chì, once
│ không còn hợp với mình, bạn sửa lại lúc nào  │
│ cũng được.                                   │
│                                              │
│ Đang bớt                                     │  Mục, when live plans
│ Bớt: Xem YouTube trên sofa                 › │  RowButton → /break/:id
│ Đã tránh 2 lần trong tuần qua. Lúc lỡ: mệt   │
│ sau giờ làm; vừa ăn tối xong. Kế hoạch cần   │
│ chỉnh một chút.                              │
│                                              │
│ Ngày bình thường                             │  Mục, only when rerunDue
│ Lần trước bạn kể lại ngày bình thường vào    │
│ 19/09/2026. Từ đó đến giờ có gì đổi không?   │
│ [ Kể lại ngày bình thường ]                  │  secondary
│                                              │
│ Vài dòng ghi lại (không bắt buộc)            │  Mục
│ Điều gì đã giúp bạn trong tuần qua?          │
│ [ Ví dụ: để sách sẵn trên bàn ăn         ]   │  TextInput 17px
│ Điều gì làm bạn thấy khó?                    │
│ [ Ví dụ: hai tối về muộn                 ]   │
│ Tuần tới bạn muốn thử chỉnh gì?              │
│ [ Ví dụ: giãn cơ ngay sau khi thay quần áo ] │
│ Vì sao nên nhìn lại?                         │  link → #/about/nhin-lai
├──────────────────────────────────────────────┤
│ [                   Xong                   ] │  primary, PinnedFooter
└──────────────────────────────────────────────┘
```

- **Mode.** Full mode applies when `week === reviewWeek(today)`. Notes mode applies otherwise, which is only reachable for a saved review that has a note.
- **Title and lead.**
  - The title is `title` ("Nhìn lại tuần qua").
  - The lead is `lead(formatDayMonth(from), formatDayMonth(to))`, or `leadToday(from)` when `includesToday` (Sunday).
- **Last week's note.** `lastNext(text)` shows under the lead when `summary.lastNext` is set. It asks nothing back.
- **Backfill.** `BackfillBlock` renders with `pending = summary.pending` and the new prop `showLater={false}`, when that list is not empty. The copy and the three one-tap answers are unchanged (the second reads `Nghỉ` since 2026-10-25). It stays a list of 3 rows with `Xem thêm`; Ngày shows one day at a time.
- **Tuần qua.** One block per entry in `summary.identities`:
  - **Identity row.** A `RowButton` with the label `identityRow(statement)` and the `ariaLabel` `identityEditName(statement)`. It opens `/identities/:id`.
  - **Strip.** When `added > 0`, a `Tally size="strip"` over `strokes`, with `role="img"` and the label `votesStripLabel(total, added, statement)`, followed by `votesTotal(total)`.
  - **No votes this week.** No strip is drawn. The line is `votesKept(total)`, or `votesZero` when `total === 0`.
  - **Habits.** One `RowButton` per `WeekHabitRow`, indented one step (`--space-4`). The label is the current two-minute text and the sub is `habitWeekLine(row)` (§14.7).
  - **Advice button.** When `advice.kind` is `upgrade` or `shrink`, a 44px text button `Tăng cường độ` or `Giảm cường độ` follows, with the accessible name `adviceName(label, text)`. It opens the dialog over R1. After a save, the advice is recomputed and the button goes away.
  - **Note.** `identityNote` appears once, at the end of the section.
- **Đang bớt.** One `RowButton` per entry in `summary.plans`, with the label `plan.row(entry.label)` and the sub `planWeekLine(p)`. Its target is `paths.breakReflect(id)` when `reviewDue`, else `paths.breakPlan(id)`.
- **Ngày bình thường.** Shows only when `rerunDue`.
  - The text is `dayDue(formatDateNumeric(lastRun.on))`, or `dayNever` when there is no run.
  - The button `Kể lại ngày bình thường` follows the hand-off in §14.2.
- **Notes.** Three `Field` and `TextInput` pairs with `autoCapitalize="sentences"` and `maxLength={200}`.
  - Each one saves on blur through `recordWeeklyReview` (the `CommitFields` pattern).
  - The first non-empty blur creates the record.
  - Clearing a field clears that note.
  - While a note has focus, `Screen footerSticky={false}`, so the keyboard does not cover two inputs.
- **`Xong`.** Always records, even with every field empty. The offer then goes away, but an empty record adds no history row. Only an R1 left open past the one-day grace (opened on a Saturday, still open after Monday's day start) has its save refused. `Xong` then shows `notSaved` instead of `saved` and still goes back, so the user is never told nothing.
- **Empty.** When `identities` and `plans` are both empty (everything was retired since), the `empty` line replaces both sections.
- **Notes mode (a past saved week).**
  - The title is `titlePast(formatDayMonth(from), formatDayMonth(to))` and the lead is `pastLead`.
  - It shows the three filled, editable fields, the "Vì sao nên nhìn lại?" link and `Xong`.
  - It computes and shows no votes, habits, plans, backfill, last-week note or Ngày bình thường block.
  - Leaving it never dismisses anything.
- **Accessibility.**
  - Every `RowButton` is at least 48px tall.
  - Strips have `role="img"`.
  - Inputs use `Field` labels.
  - There is no live region, because the toast announces the save.

#### S1 Kể lại ngày (`#/scorecard/again`, `ListPass mode="rerun"`)

This is the O2/T4 component, run over the existing data:
- `StepHeader` "Bước 1 trên 2" with `‹ Quay lại`;
- the title `listTitle`;
- the lead `listLead(formatDateNumeric(latestRun.on))`, or `listLeadFirst` when there is no run;
- no `Đánh giá lại` button. The inversion hint stays.

Adding, editing, moving and deleting work as in T4, including the dependents dialog. The primary is `Tiếp`. It is always enabled and pushes S2 carrying `rerunBase`.

#### S2 Đánh giá lại (`#/scorecard/again/rate`, `RatePass mode="rerun"`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại   Bước 2 trên 2  Giữ phần còn lại │  StepHeader; right action
│ …compact list with current glyphs…           │
├──────────────────────────────────────────────┤
│ Ăn tối                                       │  focused entry
│ [ +   Có giúp                              ] │  current rating checked
│ [ =   Không giúp, cũng không cản           ] │
│ [ −   Đi ngược                             ] │
│ Quay lại   Bỏ qua   Thêm lý do               │  text buttons (as editDay)
└──────────────────────────────────────────────┘
```

- It behaves like `editDay`:
  - the current rating is checked;
  - a tap on any radio rates the entry and advances;
  - `Bỏ qua` keeps the rating and advances.
- It starts at the first entry. The question and the first-time note are as in O4. No previous-run rating is shown.
- **Header.** The right action `Giữ phần còn lại` (in place of `Để sau`) keeps the remaining entries as they are and finishes.
- **Finish.** On the last entry the primary is `finish` ("Xem thay đổi"). The finish and `Giữ phần còn lại` both run `recordScorecardRun` and the S3 hand-off (§14.2). On a DomainError, the `failed` toast shows and the user stays on S2. `finishRating` is not called.

#### S3 Ngày bình thường đã đổi thế nào (`#/scorecard/runs/:id`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ Ngày bình thường đã đổi thế nào              │  h1
│ So với lần bạn kể lại ngày vào 08/09/2026.   │  lead, Phụ
│                                              │
│ Đánh giá đã đổi                              │  Mục
│ +  Ăn tối                                    │  glyph = new rating, Chì, aria-hidden
│    Trước đây: không giúp, cũng không cản.    │  Phụ, Chì
│    Bây giờ: có giúp                          │
│ +  Lên giường                                │
│    Trước đây: không giúp, cũng không cản.    │
│    Bây giờ: có giúp                          │
│                                              │
│ Việc mới trong ngày                          │  Mục
│ =  Về đến nhà                                │
│    Đánh giá: không giúp, cũng không cản      │
│                                              │
│ Không còn trong ngày                         │  Mục
│ −  Xem điện thoại lúc ăn sáng                │  glyph = old rating
│    Trước đây: đi ngược                       │
│                                              │
│ Thói quen mới gắn vào ngày                   │  Mục
│ ■  Mở sách, đọc 1 trang                      │  6px Mực tím square
│ ■  Trải thảm, giãn cơ 1 động tác             │
│                                              │
│ 13 việc giữ nguyên như lần trước.            │  Phụ
│ Không có thay đổi nào là đúng hay sai. Thấy  │  Phụ, Chì
│ ngày của mình đổi ra sao đã là đủ.           │
│ Vì sao cần ghi lại ngày?                     │  link → #/about/nhin
├──────────────────────────────────────────────┤
│ [                   Xong                   ] │
└──────────────────────────────────────────────┘
```

- **Data.** `scorecardDiff(data, previousRun(data, id), run)`.
- **Group order.** `changed`, `added`, `gone`, `habitsAdded`, `habitsRetired`, `plansStarted`. Empty groups are left out.
- **Sub lines.**
  - `changed`: `fromTo(spoken(from), spoken(to))`.
  - `added`: `addedRating(spoken(to))`.
  - `gone`: `from(spoken(from))`.
  - A rename adds `renamed(previousLabel)`.
  - `plan` adds `planLive` or `planEnded`.
  - `spoken` is `vi.common.ratingSpoken`, with `vi.onboarding.rate.unrated` for null.
- **Rows** are plain `<ul>`/`<li>` elements with no buttons. A row's accessible text is its label followed by its sub lines.
- **Color.** Mực and Chì only, apart from the built-habit squares.
- **Edge cases.**
  - First run (`first`), including the baseline reached by a deep link: the lead is `first`, followed by one `vi.onboarding.counts(…)` sentence over `after`. No groups.
  - No change at all: `nothing` replaces the groups and the unchanged line.

#### Bản thân (T2)

```
│ Người bạn đang trở thành                     │  h1 (no lead, no link: see T2, 2026-10-24)
│ [▦] Nhìn lại tuần                          › │  item, top (only while due)
│     12/10 đến 18/10                          │
│ …identity cards, Đang bớt…                   │
│ Nhìn lại                                     │  SectionHeading, before "Đã cất"
│ [↺] Kể lại ngày bình thường                › │  item → useStartRerun
│     Lần trước: 19/09/2026                    │  (or "Chưa có lần nào")
│ Các lần trước                              ⌄ │  disclosure, collapsed
│   Tuần từ 05/10 đến 11/10                  › │  → #/review/2026-10-05
│   Ngày bình thường, 19/09/2026             › │  → #/scorecard/runs/:id
```

- **Top row.** It shows while `canOpenReview(data, reviewWeek(today), today)` holds and no review is saved for that week. It ignores `reviewDismissedWeek`. It opens through `useOpenReview`.
- **"Các lần trước".** It lists reviews with at least one note and runs that have a predecessor, newest first.
  - Reviews sort by their Sunday (`addDays(week, 6)`) and runs by `on`. On the same date the run comes first.
  - It uses the same disclosure as "Đã cất", and it is hidden when the list is empty.

#### Cài đặt (T3)

No change.

#### Về phương pháp (A): two new cards

| slug | Title | Body | Button |
|---|---|---|---|
| `vua-suc` | Vừa sức | Lúc mới bắt đầu, bản 2 phút nhẹ là đúng: việc cần nhất là có mặt. Khi đã làm đều, ta dễ giữ một việc nhất khi nó chỉ hơi quá sức mình một chút: không dễ đến mức nhàm, không khó đến mức nản. Lúc đó điều khiến người ta bỏ thường là sự nhàm chán, không phải độ khó, và những hôm chán mà vẫn có mặt là những hôm giữ thói quen lại. Thấy nhẹ quá thì nâng một chút, thấy nặng quá thì thu nhỏ lại. | none |
| `nhin-lai` | Nhìn lại | Khi một việc đã thành thói quen, ta làm nó mà ít để ý, kể cả lúc nó đang lệch dần. Mỗi tuần dừng lại một phút để xem mình đã làm gì, điều gì giúp, điều gì làm khó, là cách chỉnh sớm trước khi lệch xa. Câu “Tôi là người…” cũng không cần giữ chặt: khi cuộc sống của bạn đổi, câu đó có thể đổi theo. | `Nhìn lại tuần` → `#/review` |

- **Card order:** `nhin`, `phieu`, `gan`, `hai-phut`, `vua-suc`, `don-bay`, `khong-lo-hai-lan`, `cham`, `bot`, `nhin-lai`.
- **Tool button.** `CARD_TOOL['nhin-lai'] = 'review'`. AboutCard shows it only when `canOpenReview(data, reviewWeek(today), today)`, in the same way it hides tools before onboarding.
  - It opens the week `#/review` would pick, straight through `useOpenReview`, so `reviewBase` holds as from the other openers.
  - Reached from that R1's own "Vì sao nên nhìn lại?" (history state `fromReview: week`), it goes back to that R1 instead of stacking a second one.
- **Contextual links:**
  - Mức → `vua-suc`;
  - R1 → `nhin-lai`;
  - S3 → `nhin`.

---

### 14.5 Integration with Ngày and the habit row geometry (T1)

- **Rows do not change.** No feel, review or run state ever appears on a row.
  - The habit row keeps its label plus at most 3 lines, the check control at x328–376 and the amber exception.
  - A check-off never changes row height, and line A still swaps to the vote line for 3s.
- **The toast** is the only check-off surface that grows (§14.4). It floats above the tab bar and never pushes content.
- **Blocks above the timeline:** unchanged from v1.1.
- **Foot, in order:** `Thêm thói quen mới`, **review offer (new)**, backup reminder.
- **Jump pill, scroll-on-open, now line, collapsed runs:** unchanged.

**Accessible names**

| Control | Name | Notes |
|---|---|---|
| Toast choices | `role="group"`, `aria-label` "Hôm nay bạn thấy việc này nhẹ hay nặng?" (`vi.habit.feel.askToast`) | Buttons "Nhẹ quá", "Vừa sức", "Nặng quá" with `aria-pressed`. The toast text is already announced by the toast slot |
| Sheet `FeelGroup` | `aria-label` "Hôm nay bạn thấy cường độ này thế nào?" (`vi.habit.feel.ask`), under Cường độ; the reveal button is "Ghi cảm giác về cường độ này" with `aria-expanded` | Same buttons |
| Review offer | Banner text as shown; buttons "Nhìn lại tuần", and "Để sau, nhìn lại tuần" (visible text "Để sau") | Not a live region |
| R1 identity row | "Sửa câu: Tôi là người {statement}" | |
| R1 advice button | "Tăng cường độ: {two-minute text}" or "Giảm cường độ: {two-minute text}" | |
| Check control | Unchanged: "Đã làm: {action}" | |

- **Bản thân.** Only the top row and the "Nhìn lại" section are new. The identity tallies, counts and plan rows do not change.
- **Color rule check.**
  - Toast choices are Giấy on Mực, with no violet.
  - The sheet `FeelGroup` uses violet secondary buttons, which is allowed because they concern a built habit.
  - R1's identity strips are votes, so they use Mực tím.
  - S3 uses Mực tím only for the built-habit squares.
  - R1's plan rows and all S3 entry rows use Mực and Chì.

---

### 14.6 Domain logic

Everything here is pure: no `Date.now`, no randomness, no DOM and no storage. The new files are `domain/feel.ts`, `domain/review.ts`, `domain/scorecardRuns.ts` and `domain/reflectCommands.ts`. Their commands are re-exported from `commands.ts`, and `purity.test.ts` covers all four files.

**Constants**
- `FEEL_ASK_EVERY_DAYS = 7`
- `FEEL_ASK_MIN_DAYS = 7`
- `FEEL_WINDOW_DAYS = 28`
- `FEEL_LIGHT_COUNT = 2`
- `RERUN_DUE_DAYS = 28`
- `REVIEW_LAST_START_OFFSET = 4` (Friday, counted from Monday)
- `REVIEW_NOTES_MAX = 3`
- `REVIEW_SUNDAY_FROM_MIN = 1020` (17:00)
- `REVIEW_TEXT_MAX = 200`

#### `time.ts` (added)

```ts
weekStart(d: DateKey): DateKey   // addDays(d, −mondayIndex(weekdayOf(d)))
logicalDateOf(iso: ISODateTime, tzOffsetMin: number, dayStartMin: Minute): DateKey | undefined
// undefined when Date.parse fails. local = UTC ms + tzOffsetMin minutes; the date of that local
// instant, minus one day when its minute of day < dayStartMin.
```

#### `feel.ts`

```ts
FEELS: readonly Feel[] = ['light', 'right', 'heavy']
feelOn(checkIns, habitId, date): Feel | undefined          // done check-in's feel
recentFeels(h, checkIns, today, n = 3): Feel[]
// done check-ins of h with a feel, date in [max(currentLevel(h, today).from, today − 27), today], newest first
feelSignal(recent: readonly Feel[]): 'light' | 'heavy' | undefined
// recent[0] === 'heavy' -> 'heavy'; the FEEL_LIGHT_COUNT newest exist and are all 'light' -> 'light'
levelAdvice(h, s: Pick<HabitStats, 'rhythm' | 'upgrade' | 'feel'>, th: Settings['upgradeThreshold']): LevelAdvice | null
// 1. h.lifecycle !== 'active' || s.rhythm.state === 'missedTwice'             -> null
// 2. s.feel.signal === 'heavy'                                                 -> { shrink }
// 3. s.upgrade.eligible                                                        -> { upgrade, reason: signal === 'light' ? 'light' : 'steady', done, window }
// 4. signal === 'light' && s.upgrade.considered >= th.window && s.upgrade.done < th.minDone -> { cue }
// 5. else                                                                      -> null
feelAskDue(data, h, today): boolean
// level = currentLevel(h, today)
// h.lifecycle === 'active' && todayState(h, …) === 'pending'
// && diffDays(today, h.startDate) >= FEEL_ASK_MIN_DAYS      (the habit's age, whatever its level)
// && no done check-in of h, dated in [max(level.from, today − (FEEL_ASK_EVERY_DAYS − 1)), today),
//    has feel or feelAsked
// && data.progress.feelAskedOn !== today
// && no done check-in of any habit dated today has feelAsked
```

`rhythm.ts` changes:
- `upgradeEligibility` also returns `considered`, the length of the considered-day list it already builds.
- `habitStats` adds `feel: { recent, signal: feelSignal(recent) }` and `advice: levelAdvice(h, …, settings.upgradeThreshold)`.
- `habitsInDayOrder` is exported from `votes.ts`.

#### `review.ts`

```ts
reviewWeek(today): DateKey               // weekdayOf(today) === 0 (CN) ? weekStart(today) : addDays(weekStart(today), −7)
weekRange(week, today): { from: DateKey; to: DateKey; includesToday: boolean }
// from = week; to = min(addDays(week, 6), today); includesToday = to === today
isReviewable(data, week): boolean
// onboarding done && (some habit with lifecycle !== 'retired' && startDate <= addDays(week, 4)
//                     || some live plan with startDate <= addDays(week, 4))
reviewOffered(data, today, nowMin): boolean
// w = reviewWeek(today); onboarding done
// && ((weekdayOf(today) === 0 && dayRel(nowMin, ds) >= dayRel(REVIEW_SUNDAY_FROM_MIN, ds)) || weekdayOf(today) === 1)
// && isReviewable(data, w) && !data.weeklyReviews[w] && data.progress.reviewDismissedWeek !== w
hasNotes(r: WeeklyReview): boolean       // helped || hard || next
canOpenReview(data, week, today): boolean
// (week === reviewWeek(today) && isReviewable(data, week)) || (data.weeklyReviews[week] && hasNotes(it))
weekHabit(h, checkIns, week, today, backfillDays): HabitWeek
weekSummary(data, week, today): WeekSummary       // only called for week === reviewWeek(today)
reflectHistory(data): ({ kind: 'week'; review: WeeklyReview } | { kind: 'run'; run: ScorecardRun })[]
```

**`weekHabit` rules.** For each day d in `[from, to]`:
- before today, `s = dayStatus(h, checkIns, d, today, backfillDays)`;
- on today, when `isScheduled(h, today)`, `'done'` or `'skipped'` from today's check-in, otherwise `'notCounted'`. Today is never a miss.

The fields come from those statuses:
- `done`, `considered`, `unconfirmed` and `skipped` are counts over them.
- `recoveries` counts the done days in range whose previous considered status is `missed` or `implicitMiss`. The previous status may lie before `from`, found by walking back at most 60 days, so a miss on the previous Sunday followed by a done on Monday counts.
- `state` is `'paused'` when `isPaused(h, d)` holds for every d in range with `d >= h.startDate` (and there is one), or for every such d that `scheduleOn(h, d)` covers (and there is one: a weekdays habit paused Monday to Friday and resumed on Saturday or Sunday is paused), otherwise `'noSchedule'` when no d in range `isScheduled`, otherwise `'counted'`. A week of rest days, or one whose only scheduled day is today and still open, is `'counted'`.

**`weekSummary` rules**
- **`habits`:** non-retired habits with `startDate <= to`. `rhythm` is `habitStats(data, h, today).rhythm.state` and `advice` is `habitStats(…).advice`, both current.
- **`identities`:** every identity (archived ones included) that owns a listed habit or has `added > 0`, in the order `IdentitiesScreen` lists them, with archived ones last.
  - `strokes = voteStrokes(data, { identityId }, to, diffDays(to, from) + 1)`, and `added = strokes.length`.
  - `total = votes(data, { identityId })`.
  - Its habits are in `habitsInDayOrder`.
- **`plans`:** live plans with `startDate <= to`, in entry order.
  - `avoided` is the number of `avoided` events dated in range.
  - `notes` are the non-empty slip `cueNote`s dated in range, newest first, at most `REVIEW_NOTES_MAX`.
  - `logged` is true when any event (avoided or slip) is dated in range. It is never a count, so a slip with no note is not read as nothing.
  - `reviewDue = reviewDue(plan, today)` and `checkDue = slipCheckDue(plan, entry, today)`.
- **`pending`:** `pendingConfirmations(data, today)` filtered to `[from, to]`.
- **`lastNext`:** `data.weeklyReviews[addDays(week, −7)]?.next`.
- **`rerunDue = rerunDue(data, today)`**, and `lastRun = latestRun(data)`.

**`reflectHistory`** returns reviews with notes and runs with a predecessor, sorted as in §14.4 Bản thân.

#### `scorecardRuns.ts`

```ts
runsInOrder(data): ScorecardRun[]                // ascending by at, then id
latestRun(data): ScorecardRun | undefined
previousRun(data, runId): ScorecardRun | undefined
snapshotEntries(data): ScorecardRunEntry[]       // sortedEntries(data.entries) (non-archived) -> { id, label, rating, role? }
runCounts(entries: readonly ScorecardRunEntry[]): RatingCounts
rerunDue(data, today): boolean                   // onboarding done && (!latest || diffDays(today, latest.on) >= RERUN_DUE_DAYS)
matchRuns(prev, next): { pairs: [ScorecardRunEntry, ScorecardRunEntry][]; gone: ScorecardRunEntry[]; added: ScorecardRunEntry[] }
scorecardDiff(data, prev: ScorecardRun | undefined, next: ScorecardRun): RunDiff
```

**Matching (`matchRuns`)** is one-to-one, in this order:
1. **Bookends by role.** `wake` pairs with `wake` and `sleep` with `sleep`, whatever their ids.
2. **By id.** The same id is the same entry, even when renamed or moved. `previousLabel` is set when the labels differ after `normalizeVi` (in `scorecardDiff`, for a pair from any step). A difference in case, inner spaces or Unicode form alone is not a rename.
3. **By text.** Remaining entries whose labels are `sameText` (`normalizeVi` and `foldVi` equal) pair in day order, first unmatched with first unmatched. This covers an entry deleted and re-added in Sửa ngày.
4. **Leftovers.** Prev entries left over go to `gone`, and next entries left over go to `added`.

Both sides are snapshots, so archiving after a run never matters.

**`scorecardDiff` rules**
- `first` is `prev === undefined`. A first diff fills only `after`, and every list is empty.
- A pair with differing ratings goes to `changed`, including null to a rating and a rating to null. A pair with equal ratings counts as `unchanged`, renamed pairs included.
- `after = runCounts(next.entries)`.
- **`plan` on a row:**
  - `'live'` when a plan on that entry id has `createdAt <= next.at` and either status `active` or `endedAt > next.at`;
  - `'ended'` when its `endedAt <= next.at`.
- **`habitsAdded`:** habits with `prev.at < createdAt <= next.at`, excluding those with `retiredAt <= next.at`. The text is `currentLevel(h, next.on).text`.
- **`habitsRetired`:** habits with `prev.at < retiredAt <= next.at`.
- **`plansStarted`:** plans with `prev.at < createdAt <= next.at`. The label comes from the next snapshot, otherwise from the live entry.
- **Habits never appear as entries.** An entry that anchors habits is matched and rated like any other.

#### Commands (`reflectCommands.ts` unless noted)

Every command has the shape `(data, input, ctx) => AppData`. None bumps the rev, and a no-op returns `data`.

| Command | Input | Rules | Errors |
|---|---|---|---|
| `setFeel` | `{ habitId; date; feel: Feel \| null }` | The date must be loggable and its check-in done. `null` clears `feel` and keeps `feelAsked`. The same value is a no-op | `NOT_FOUND {habitId}`; `DATE_NOT_LOGGABLE`; `INVALID_INPUT {reason: 'notDone'}` or `{reason: 'feel'}` |
| `recordWeeklyReview` | `{ week; helped?; hard?; next? }` | Upserts `{ week, at: ctx.now, … }`. `undefined` keeps a field. Empty or whitespace text clears it. Text is trimmed and capped at 200 characters | `INVALID_INPUT {reason: 'week'}` when `week` is not a Monday `DateKey` or is `> reviewWeek(today)`; `INVALID_INPUT {reason: 'notReviewable'}` when no record exists and (`week` is neither `reviewWeek(today)` nor `reviewWeek(today − 1)`, or `!isReviewable`). The second value differs only on a logical Sunday, for an R1 opened on the Saturday |
| `dismissWeeklyReview` | `{ week }` | `progress.reviewDismissedWeek = week`. A no-op when it is already equal | `INVALID_INPUT {reason: 'week'}` when `week` is not a Monday |
| `recordScorecardRun` | `{}` | `entries = snapshotEntries(data)`. `kind` is `'baseline'` when no run exists, else `'rerun'`. `on = ctx.today`, `at = ctx.now`, `id = ctx.newId()`. When the latest run is a `rerun` with `on === today`, it is replaced in place and keeps its id | `INVALID_INPUT {reason: 'empty'}` when there is no non-bookend entry |
| `logDay` (changed, `commands.ts`) | adds `askFeel?: true` | `status 'done'` with `askFeel` writes `feelAsked: true` and sets `progress.feelAskedOn = ctx.today`. Done over an existing done keeps `feel` and `feelAsked`. Every other replacement drops both | as in v1 |
| `shrinkHabit`, `levelUpHabit` (changed) | as in v1 | They also remove `feel` and `feelAsked` from that habit's check-in dated `ctx.today`, in the same command, so one undo restores everything. `progress.feelAskedOn` stays, so the day's one ask stays used for every other habit | as in v1 |
| `completeOnboarding` (changed) | as in v1 | Also records the baseline run (`ctx.newId()`) when no run exists and a non-bookend entry exists | as in v1 |

**Undo.**
- None of the new commands takes an `undoLabel`.
- `appStore.apply(cmd, input, { extendUndo: label })` keeps the current snapshot and label untouched only when `undo?.label === label`. Otherwise it behaves as an unlabelled apply, which drops the snapshot.
- The toast's `onPick` passes the check-off's label, so `Hoàn tác` restores the state before the check-off.
- `setFeel` from the sheet is a plain unlabelled apply.
- R1's `dismissWeeklyReview` (§14.2) is applied with `keepOnUndo: true`. The command also runs on the current snapshot, which keeps its label, so a later `Hoàn tác` restores everything but the dismissal. Without a snapshot it is a plain unlabelled apply.

**Purity rules.**
- `review.ts` and `scorecardRuns.ts` read only `AppData` and the `today` and `nowMin` passed to them.
- `logicalDateOf` is the only place that turns an ISO time into a logical day, and it takes the offset as a parameter.

#### Unit tests to write (Vitest, `domain` project, both TZ runs)

| File | Tests |
|---|---|
| `time.test.ts` (added) | `weekStart`: '2026-10-22' → '2026-10-19'; '2026-10-25' (CN) → '2026-10-19'; '2027-01-01' → '2026-12-28'; '2026-11-01' → '2026-10-26'; '2026-03-08' → '2026-03-02'. `logicalDateOf('2026-10-18T18:30:00.000Z', 420, 240)` → '2026-10-18' (local 01:30 is before 04:00); the same at offset 0 → '2026-10-18'; '2026-10-18T21:30:00.000Z' at 420 → '2026-10-19'; an invalid string → undefined |
| `feel.test.ts` | `recentFeels`: window edges (27 vs 28 days back), the level boundary after `shrinkHabit`, newest first, `n`. `feelSignal`: [heavy] → heavy; [heavy, light] → heavy; [right, heavy] → undefined; [light, light] → light; [light] → undefined; [light, right] → undefined; [right, right] → undefined. `levelAdvice`: each of rules 1–5; eligible + light → reason 'light'; light at 20 days on the level → null; at 21 days with 12/14 → upgrade/light; light with 14 considered and 11 done → cue; light with 13 considered → null; missedTwice hides an eligible upgrade; paused → null; heavy beats eligible → shrink. `feelAskDue`: false 3 and 6 days after a habit's start, true 7 days after; false the day after a feel or `feelAsked`, true 7 days later; true on an `upgrade` level the day after it starts; false for H5 when another habit was asked earlier today; false on bonus and before-start days; false when today is done; true the day after a same-day shrink; false 2 days after the start of a habit shrunk the next day, true 7 days after the start; after an ask and a same-day shrink or level-up of that habit, another habit is false that day and true the next; `progress.feelAskedOn` of today alone → false |
| `review.test.ts` | `reviewWeek`: T2 '2026-10-19' → '2026-10-12'; T7 '2026-10-24' → '2026-10-12'; CN '2026-10-25' → '2026-10-19'; logical Sunday at 00:40 Monday with dayStart 240 → '2026-10-19'. `weekRange` `includesToday` on Sunday. `isReviewable`: habit starting Friday → true, Saturday → false; only a live plan → true; only retired habits → false. `reviewOffered`: CN 10:00 → false; CN 18:00 → true; CN 00:40 calendar Monday (logical CN) → true; T2 08:00 → true; T3 → false; false after `dismissWeeklyReview`; false once a review is saved; true again on the next Sunday for the new week. `canOpenReview`: a saved old week with notes → true; a saved old week without notes → false; an unsaved old week → false. `weekHabit`: a daily habit with 7 done; a weekdays habit on a Sunday review (T7 and CN are not considered); today pending on Sunday is not a miss; unconfirmed counted apart; a recovery after a miss on the previous Sunday; paused all week → 'paused'; a mid-week pause → 'counted'; paused from a mid-week start day → 'paused'; a week of rest days → 'counted' with `skipped`; today's rest day counts as skipped, a bonus skip does not; a Sunday-only habit pending on its Sunday → 'counted'. `weekSummary`: `added === strokes.length`; a habit under an archived identity still listed; a plan's `avoided` and `notes` (at most 3, newest first, empty notes skipped); a retired habit excluded; `pending` filtered to the range; `lastNext` read from week − 7; `logged` true for slips with no note and false with no event in range |
| `scorecardRuns.test.ts` | `snapshotEntries` order and archived exclusion; `runCounts`. `matchRuns`: id match with a rename (`previousLabel`); no `previousLabel` when the labels differ only in case, inner spaces or Unicode form, paired by id or by text; bookends by role with different ids; `sameText` pairing after delete and re-add; leftovers. `scorecardDiff`: '−' → '+', '+' → '−', '−' → '=', null → '+', '+' → null all land in `changed`; added, gone and unchanged counts; `after`; `plan` 'live' and 'ended' relative to `next.at`; `habitsAdded` edges (`createdAt === prev.at` excluded, `=== next.at` included); a habit created and retired in between excluded; `habitsRetired`; `plansStarted`; `first`. `rerunDue` at 27 and 28 days, and with no run |
| `reflectCommands.test.ts` | `setFeel`: sets, changes, clears (keeps `feelAsked`), no-op; `notDone` on missed or skipped; `DATE_NOT_LOGGABLE` at 8 days. `logDay`: `askFeel` writes `feelAsked` and `progress.feelAskedOn`, which a same-day shrink keeps; done over done keeps both; done over missed has neither; `setSize` keeps both. `shrinkHabit` and `levelUpHabit` clear today's feel and `feelAsked`. `recordWeeklyReview`: create, update, clear a text, 200-character cap; non-Monday → 'week'; future week → 'week'; unsaved old week → 'notReviewable'; the previous week saved on the Sunday right after it (grace), 'notReviewable' from Monday; saved old week edits. `dismissWeeklyReview`. `recordScorecardRun`: first → baseline, later → rerun, same-day replace keeps the id, only bookends → 'empty'. `completeOnboarding` records one baseline, once |
| `rhythm.test.ts` (added) | `upgradeEligibility.considered`; `habitStats.feel` and `advice` wired up |
| `validation.test.ts` (added) | v3 round trip. Unknown `feel` → INVALID_INPUT. `feel` on a skipped check-in dropped. `feelAsked: 'yes'` dropped. A review key differing from its `week` → INVALID_INPUT. A non-Monday review dropped. Empty notes dropped. A run with duplicate entry ids keeps the first. A run with no entries dropped. `reviewDismissedWeek` read. `feelAskedOn` read, and a value that is not a DateKey dropped |
| `migrations.test.ts` (updated) | `MIGRATIONS` has length 2. The v2 fixture → v3 with a baseline: entries in order, archived excluded, `on` from the newest check-in's offset (the UTC+7 case above), `at === updatedAt`. Onboarding not done → `{}`. No check-ins → UTC date. v1 → v3 through both steps. The v3 fixture validates unchanged. A v4 document → `SCHEMA_NEWER` |
| `seed.test.ts` (added) | For 7 consecutive `today` values: H1 advice upgrade/light on a `start` level; H3 shrink; H4 null; `feelAskDue` H5 true, H4 true on T2–T6 and false on T7 and CN, H1 and H3 false; R0 counts 5/5/10 and R1 counts 7/4/9; the R0→R1 diff matches §14.3; `rerunDue` true; `weeklyReviews[reviewWeek − 7]` exists with notes; `weekSummary.lastNext` set; `reviewOffered(…, hm(18))` is true exactly on CN and T2. On a T2 `today`, P2's row has `avoided` 2, notes ['mệt sau giờ làm', 'vừa ăn tối xong'] and `checkDue` true |
| `appStore.test.ts` (added) | `extendUndo` with a matching label keeps the snapshot, and `revertUndo` restores the state before the check-off (no check-in, no feel, no `feelAsked`). With a different label or no snapshot, `undo` ends null. `keepOnUndo` makes the change on the snapshot too and keeps its label, so `revertUndo` removes the check-in but keeps `reviewDismissedWeek`. Without a snapshot, `undo` stays null |
| `copy.test.ts` (added) | Walks `vi.review`, `vi.scorecardRun`, `vi.habit.feel` and `vi.identities.reflect`, and lints the outputs of `habitWeekLine`, `planWeekLine` and `recentFeelsText` over samples that cover every branch |

---

### 14.7 Copy

Every interpolation takes only strings or numbers. "Thỏa", "Xóa", "Hủy" and "khỏe" follow §10. No string contains "%", " — ", " · ", a streak word, a day counter, an "n trong 7" or an all-caps word.

```ts
// src/copy/vi/review.ts (new)
export const review = {
  // ----- Ngày offer -----
  offer: 'Một tuần đã qua. Bạn có thể dành khoảng một phút để nhìn lại.',
  offerSunday: 'Tuần này sắp qua. Bạn có thể dành khoảng một phút để nhìn lại.',
  offerOpen: 'Nhìn lại tuần',
  offerLater: 'Để sau',
  offerLaterName: 'Để sau, nhìn lại tuần',
  offerLaterToast: 'Bạn vẫn có thể nhìn lại trong Bản thân.',
  notYet: 'Khi thói quen đầu tiên đã có vài ngày, bạn sẽ nhìn lại tuần ở đây.',

  // ----- R1 -----
  title: 'Nhìn lại tuần qua',
  titlePast: (from: string, to: string) => `Tuần từ ${from} đến ${to}`,      // formatDayMonth
  lead: (from: string, to: string) => `Từ ${from} đến ${to}.`,               // formatDayMonth
  leadToday: (from: string) => `Từ ${from} đến hôm nay.`,
  pastLead: 'Những gì bạn đã ghi cho tuần này.',
  lastNext: (text: string) => `Tuần trước bạn định thử: “${text}”`,

  weekHeading: 'Tuần qua',
  identityRow: (statement: string) => `Tôi là người ${statement}`,
  identityEditName: (statement: string) => `Sửa câu: Tôi là người ${statement}`,
  votesStripLabel: (total: number, n: number, statement: string) =>
    `${total} lần là người ${statement}, ${n} lần trong tuần qua`,
  votesTotal: (total: number) => `Tổng cộng ${total} lần là người này.`,
  votesKept: (total: number) => `Tổng cộng ${total} lần là người này, không mất lần nào.`,
  votesZero: 'Chưa có lần nào. Mỗi lần làm là thêm một lần là người này.',
  identityNote: 'Câu “Tôi là người…” không cần giữ mãi. Thấy không còn hợp với mình, bạn sửa lại lúc nào cũng được.',

  habit: {
    done: (n: number) => `Đã làm ${n} lần trong tuần qua.`,
    none: 'Tuần qua chưa làm lần nào. Bản 2 phút là đủ để bắt đầu lại.',
    unlogged: 'Tuần qua chưa ghi ngày nào.',
    rested: 'Tuần qua bạn đã ghi nghỉ, không tính là lỡ.',
    restedPart: 'Tuần qua có ngày bạn ghi nghỉ, có ngày chưa ghi.',
    onlyToday: 'Tuần qua chỉ hôm nay có lịch, và bạn chưa ghi.',
    noSchedule: 'Không có lịch trong tuần qua.',
    paused: 'Tạm dừng cả tuần.',
    nowMissedTwice: 'Hai lần theo lịch gần nhất đã lỡ. Mở để chọn cách làm nhẹ hơn.',
    recovered: (n: number) => `Đã quay lại ngay sau khi lỡ: ${n} lần.`,
    adviceCue: 'Có thể đổi việc gắn vào.',
    upgrade: 'Tăng cường độ',
    shrink: 'Giảm cường độ',
    adviceName: (action: string, text: string) => `${action}: ${text}`,
  },

  plansHeading: 'Đang bớt',
  plan: {
    row: (label: string) => `Bớt: ${label}`,
    avoided: (n: number) => `Đã tránh ${n} lần trong tuần qua.`,
    quiet: 'Tuần qua chưa ghi gì cho kế hoạch này.',
    logged: 'Tuần qua bạn đã ghi lại cho kế hoạch này.',
  },

  dayHeading: 'Ngày bình thường',
  dayDue: (date: string) => `Lần trước bạn kể lại ngày bình thường vào ${date}. Từ đó đến giờ có gì đổi không?`,
  dayNever: 'Ngày bình thường của bạn có gì đổi không?',
  dayOpen: 'Kể lại ngày bình thường',

  notesHeading: 'Vài dòng ghi lại (không bắt buộc)',
  helpedLabel: 'Điều gì đã giúp bạn trong tuần qua?',
  helpedPlaceholder: 'Ví dụ: để sách sẵn trên bàn ăn',
  hardLabel: 'Điều gì làm bạn thấy khó?',
  hardPlaceholder: 'Ví dụ: hai tối về muộn',
  nextLabel: 'Tuần tới bạn muốn thử chỉnh gì?',
  nextPlaceholder: 'Ví dụ: giãn cơ ngay sau khi thay quần áo',

  empty: 'Tuần qua chưa có thói quen nào để nhìn lại. Bạn vẫn có thể ghi vài dòng.',
  why: 'Vì sao nên nhìn lại?',
  done: 'Xong',
  saved: 'Đã lưu lần nhìn lại.',
  notSaved: 'Không lưu được lần nhìn lại này.',   // Xong when recordWeeklyReview refuses (past the grace)
} as const;
```

```ts
// src/copy/vi/scorecardRun.ts (new)
export const scorecardRun = {
  listTitle: 'Ngày bình thường của bạn bây giờ',
  listLead: (date: string) =>
    `Lần trước bạn kể lại ngày bình thường vào ${date}. Thêm việc mới, xóa việc không còn làm. Chưa cần đánh giá.`,
  listLeadFirst: 'Thêm việc mới, xóa việc không còn làm. Chưa cần đánh giá.',
  next: 'Tiếp',
  keepRest: 'Giữ phần còn lại',
  finish: 'Xem thay đổi',
  failed: 'Chưa lưu được lần kể lại này. Hãy thử lại.',

  diff: {
    title: 'Ngày bình thường đã đổi thế nào',
    lead: (date: string) => `So với lần bạn kể lại ngày vào ${date}.`,     // formatDateNumeric(prev.on)
    changed: 'Đánh giá đã đổi',
    added: 'Việc mới trong ngày',
    gone: 'Không còn trong ngày',
    habitsAdded: 'Thói quen mới gắn vào ngày',
    habitsRetired: 'Thói quen đã thôi',
    plansStarted: 'Bắt đầu bớt',
    plansStartedRow: (label: string) => `Bớt: ${label}`,
    fromTo: (before: string, now: string) => `Trước đây: ${before}. Bây giờ: ${now}`,
    from: (rating: string) => `Trước đây: ${rating}`,
    addedRating: (rating: string) => `Đánh giá: ${rating}`,
    renamed: (old: string) => `Trước đây tên là “${old}”`,
    planLive: 'Đang bớt việc này',
    planEnded: 'Đã có kế hoạch bớt việc này',
    unchanged: (n: number) => `${n} việc giữ nguyên như lần trước.`,
    nothing: 'Ngày bình thường của bạn vẫn như lần trước.',
    first: 'Đây là lần đầu bạn lưu lại ngày này. Lần sau, Nếp sẽ cho bạn thấy những gì đã đổi.',
    note: 'Không có thay đổi nào là đúng hay sai. Thấy ngày của mình đổi ra sao đã là đủ.',
    why: 'Vì sao cần ghi lại ngày?',
    done: 'Xong',
  },
} as const;
```

**Additions to existing copy files**

```ts
// copy/vi/habit.ts
feel: {
  ask: 'Hôm nay bạn thấy cường độ này thế nào?',
  askToast: 'Hôm nay bạn thấy việc này nhẹ hay nặng?',
  toast: (action: string) => `Đã ghi: ${action}. Hôm nay bạn thấy việc này nhẹ hay nặng?`,
  toastMore: 'Đã ghi là làm nhiều hơn. Hôm nay bạn thấy việc này nhẹ hay nặng?',
  options: { light: 'Nhẹ quá', right: 'Vừa sức', heavy: 'Nặng quá' },
  spoken: { light: 'nhẹ quá', right: 'vừa sức', heavy: 'nặng quá' },
  reveal: 'Ghi cảm giác về cường độ này',
  why: 'Vì sao hỏi điều này?',
  recent: (counts: string) => `Gần đây bạn thấy cường độ này ${counts}.`,
  count: (feel: string, n: number) => `${feel} ${n} lần`,
  adviceLight: (done: number, window: number) =>
    `Hai lần gần đây bạn thấy cường độ này nhẹ quá, và đã làm đều ${done} trong ${window} lần gần nhất. Muốn thì nâng một chút. Giữ nguyên cũng tốt: thấy nhàm mà vẫn làm là chuyện bình thường.`,
  adviceLightStart: (done: number, window: number) =>
    `Bản 2 phút vốn nhẹ là đúng ý. Bạn đã làm đều ${done} trong ${window} lần gần nhất, hơn 3 tuần rồi. Muốn thì nâng một chút. Giữ nguyên cũng tốt.`,
  adviceHeavy: 'Lần gần đây bạn thấy cường độ này nặng quá. Giảm cường độ một chút cũng được, bước nhỏ hơn vẫn tính là đã làm.',
  adviceCue: 'Cường độ này đã nhẹ mà vẫn có hôm bị lỡ. Khi đó thường là do tín hiệu bắt đầu chưa rõ, không phải do độ khó.',
},
// The cue buttons reuse vi.habit.shrink and the existing 'Đổi việc gắn vào' (reanchor).

// copy/vi/identities.ts
reflect: {
  topRow: 'Nhìn lại tuần',
  topSub: (from: string, to: string) => `${from} đến ${to}`,          // formatDayMonth
  heading: 'Nhìn lại',
  day: 'Kể lại ngày bình thường',
  daySub: (date: string) => `Lần trước: ${date}`,                    // formatDateNumeric
  dayNever: 'Chưa có lần nào',
  history: 'Các lần trước',
  historyWeek: (from: string, to: string) => `Tuần từ ${from} đến ${to}`,
  historyRun: (date: string) => `Ngày bình thường, ${date}`,
},

// copy/vi/about.ts
cards: {
  …,
  'vua-suc': { title: 'Vừa sức', body: '…' },   // verbatim from §14.4 A
  'nhin-lai': { title: 'Nhìn lại', body: '…' }, // verbatim from §14.4 A
},
tools: { …, review: 'Nhìn lại tuần' },
```

**`copy/format.ts` addition:** `formatDayMonth(k)` turns '2026-10-12' into '12/10'.

**`copy/reviewLines.ts` (new, linted in `copy.test.ts`)**

- **`recentFeelsText(recent)`.** Counts per feel in the order light, right, heavy. It joins the non-zero values of `vi.habit.feel.count(spoken, n)` with ", ", for example "nhẹ quá 2 lần, vừa sức 1 lần".
- **`habitWeekLine(row: WeekHabitRow)`.** It joins at most two sentences with " ".
  - **Sentence 1** is the first of these that applies:
    1. `paused` when `week.state === 'paused'`;
    2. `nowMissedTwice` when `rhythm === 'missedTwice'`;
    3. `noSchedule` when `week.state === 'noSchedule'`;
    4. `done(week.done)` when `done > 0`;
    5. `none` when `considered > 0`;
    6. `rested` when `skipped > 0` and `unconfirmed === 0`, or `restedPart` when `skipped > 0` and `unconfirmed > 0`;
    7. `unlogged` when `unconfirmed > 0`;
    8. otherwise `onlyToday`. This is reachable only on a Sunday: today is the week's only scheduled day and is still open.
  - **Sentence 2** is the first of these that applies, and is left out after `paused` or `nowMissedTwice`:
    1. `adviceCue` when `advice.kind === 'cue'`;
    2. `recovered(week.recoveries)` when it is above 0.
  - Upgrade and shrink advice never appear as text, because they are the button under the row.
- **`planWeekLine(p)`.** It joins with " ", leaving out what does not apply:
  1. `avoided(n)` when n > 0;
  2. `vi.breakPlan.slipNotes(notes.join('; '))` when there are notes;
  3. `vi.breakPlan.row.check + '.'` when `checkDue`, else `vi.breakPlan.row.review + '.'` when `reviewDue`.

  When none of them applies, it returns `plan.logged` when the row is `logged` (slips with no note), otherwise `plan.quiet`. It never counts slips.

---

### 14.8 Build plan

#### Files by owner

The owners work in parallel against §14.3 and §14.6, and their files are disjoint.

**A. Domain**

| File | Change |
|---|---|
| `src/domain/types.ts` | `Feel`, `CheckIn.feel` and `feelAsked`, `WeeklyReview`, `ScorecardRun(Entry)`, `Progress.reviewDismissedWeek`, `AppData.weeklyReviews` and `scorecardRuns`, `SCHEMA_VERSION = 3`, `LevelAdvice`, `HabitStats.feel`, `advice` and `upgrade.considered`, `HabitWeek`, `WeekHabitRow`, `WeekSummary`, `RunDiff(Row)` |
| `src/domain/time.ts` | `weekStart`, `logicalDateOf` |
| `src/domain/feel.ts` (new) | §14.6 feel |
| `src/domain/review.ts` (new) | §14.6 review, `reflectHistory` |
| `src/domain/scorecardRuns.ts` (new) | §14.6 runs, matching, diff, `runCounts` |
| `src/domain/reflectCommands.ts` (new) | `setFeel`, `recordWeeklyReview`, `dismissWeeklyReview`, `recordScorecardRun` |
| `src/domain/commands.ts` | `logDay` `askFeel` and keep rules; `shrinkHabit` and `levelUpHabit` clear today's feel; `completeOnboarding` baseline; re-exports |
| `src/domain/rhythm.ts`, `votes.ts` | `upgrade.considered`; `habitStats` feel and advice; export `habitsInDayOrder` |
| `src/domain/validation.ts`, `migrations.ts` | §14.3 validators and repairs; `MIGRATIONS[1]`, `BASELINE_RUN_ID`, `newestCheckInOffset` |
| `src/domain/empty.ts`, `seed.ts`, `__fixtures__/builders.ts`, `testFactories.ts`, `__fixtures__/v3.sample.json` (new) | Schema 3; demo additions (§14.3) |
| `src/domain/*.test.ts` | §14.6 tests |

**B. Reflection feature (`src/features/review/`, new)**

| File | Content |
|---|---|
| `start.ts` | `useOpenReview(week)` |
| `guards.ts` | Mount-time guards for `#/review` and `#/review/:week` |
| `ReviewRedirect.tsx` | `#/review` |
| `WeeklyReview.tsx` | The R1 frame: mode, `leaving` ref, mount and unmount dismiss through `attempt()`, `reviewScroll` save and restore, `Xong`, the re-run hand-off, `footerSticky` |
| `IdentityWeek.tsx`, `PlanWeekRows.tsx`, `DayBlock.tsx`, `NotesFields.tsx` | R1 sections. Advice buttons open `UpgradeDialog` and `ShrinkDialog`. The notes use `CommitFields` |
| `ReviewOffer.tsx` | The Ngày foot offer (mounted by owner D) |
| `review.module.css`, `weeklyReview.test.tsx` | Styles and UI tests |
| `src/features/scorecard/CommitFields.tsx` | No change: `TextCommitField` is already exported |
| `src/copy/vi/review.ts`, `src/copy/reviewLines.ts` | §14.7 |

**C. Scorecard re-run**

| File | Change |
|---|---|
| `src/features/onboarding/ListPass.tsx` (+ `.module.css`) | `mode: 'rerun'`: "Bước 1 trên 2", title and lead, no `Đánh giá lại`, `Tiếp` pushes S2 carrying `rerunBase` |
| `src/features/onboarding/RatePass.tsx` (+ `.module.css`) | `mode: 'rerun'`: editDay behaviour, "Bước 2 trên 2", the `Giữ phần còn lại` header action, the finish label, `recordScorecardRun` and the hand-off |
| `src/features/scorecard/rerun.ts` (new) | `useStartRerun()`, the S3 exit |
| `src/features/scorecard/RunDiff.tsx`, `RunDiff.module.css` (new) | S3 |
| `src/features/scorecard/rerun.test.tsx` (new) | UI tests |
| `src/copy/vi/scorecardRun.ts` (new) | §14.7 |

**D. Habit and Today (feel rating and offer mount)**

| File | Change |
|---|---|
| `src/features/today/HabitRow.tsx` | `checkOff`: `feelAskDue`, `askFeel`, toast `choices` with `onPick` and `extendUndo`; `doMore` carries the choices with `toastMore` |
| `src/features/today/TodayScreen.tsx` | Mount `ReviewOffer` in the foot, between `Thêm thói quen mới` and the backup reminder; pass `nowMin`; focus `Thêm thói quen mới` after `Để sau` |
| `src/features/today/BackfillBlock.tsx` | `showLater?: boolean` (default true) |
| `src/features/habit/FeelGroup.tsx` (new) | Reveal button, three toggles, group name, `setFeel` |
| `src/features/habit/TodayControls.tsx` | The `FeelGroup` in the done state; the sheet's `Đã làm` uses `askFeel` and opens the group expanded |
| `src/features/habit/LevelSection.tsx` | Advice lines and buttons (§14.4 table), the recent line, the "Vì sao hỏi điều này?" link, `Tăng cường độ` hidden while missedTwice |
| `src/features/habit/habit.test.tsx`, `src/features/today/today.test.tsx` | Tests |
| `src/copy/vi/habit.ts` | The `feel` block |

**E. Identities and About**

| File | Change |
|---|---|
| `src/features/identities/ReflectSection.tsx` (new), `IdentitiesScreen.tsx` (+ `.module.css`) | Top row, the "Nhìn lại" section, "Các lần trước" |
| `src/features/about/cards.ts`, `AboutCard.tsx` | `vua-suc` and `nhin-lai`, card order, `CARD_TOOL['nhin-lai'] = 'review'` gated by `canOpenReview` |
| `identities.test.tsx`, `about.test.tsx` | Tests |
| `src/copy/vi/identities.ts`, `about.ts` | §14.7 additions |

**F. Platform, app, store, UI**

| File | Change |
|---|---|
| `src/app/routes.ts` | `paths.review`, `paths.reviewWeek(week)`, `paths.rerun`, `paths.rerunRate`, `paths.scorecardRun(id)` |
| `src/app/App.tsx` | Five `Route`s in the Switch |
| `src/store/appStore.ts` | `apply(…, { extendUndo: label })`, `apply(…, { keepOnUndo: true })` |
| `src/store/uiStore.ts` | `Toast.choices?: { habitId: Id; date: DateKey; onPick: (f: Feel \| null) => void }`; `showToast` accepts it; `dropUndoActions` keeps a toast that has choices |
| `src/ui/Overlay.tsx`, `Overlay.module.css` | `ToastView` renders `.toastChoices` (pressed state from appStore, hidden when the check-in is not done, never dismisses) |
| `src/ui/Layout.tsx` | `BannerAction.ariaLabel`; `Screen footerSticky` passed through to `PinnedFooter sticky` |
| `src/store/selectors.ts` | `useWeekSummary(week)`, `useReviewOffer(nowMin)`, `useReflectHistory()`, `useRunDiff(id)` |
| `src/store/persistence.ts` | `UPDATE_TOAST_BLOCKED` gains `'#/review/'` and `'#/scorecard/again'`. `withReflection` keeps this tab's v1.2 records (reviews, runs, `reviewDismissedWeek`, `feelAskedOn`, feels on check-ins still done) when it adopts a save from a v1.1 tab |
| `src/copy/vi.ts`, `src/copy/format.ts`, `src/copy/copy.test.ts` | Register `review` and `scorecardRun`; `formatDayMonth`; lint additions |
| `docs/SPEC.md` | Add §14 and apply the updates below |

**Spec updates (`docs/SPEC.md`)**

- **§2:**
  - "Goldilocks rule / feel rating" becomes "Toast choices, Hôm nay on the habit sheet, Mức advice (§14) \| v1.2".
  - "Weekly review, Scorecard re-run diff" becomes "R1, S1–S3 (§14) \| v1.2".
  - The "Standardize before you optimize" row is unchanged (the 21-day gate holds).
- **§3:** the five routes.
- **§4:**
  - T1: the foot offer and the toast choices. Also correct the toast duration line to "5s, or 10s with actions" to match `uiStore`.
  - T1b: Hôm nay feel, Mức advice table, and `Tăng cường độ` hidden while missedTwice.
  - T2: the top row and "Nhìn lại".
  - A: the two cards and the card order.
- **§6:** Scorecard totals 4 +, 4 −, 8 =, plus the v1.2 demo additions.
- **§7:** the types and `SCHEMA_VERSION = 3`.
- **§8.5:** `HabitStats.feel`, `advice` and `upgrade.considered`.
- **§8.11:** the commands, plus the changes to `logDay`, `shrinkHabit`, `levelUpHabit` and `completeOnboarding`.
- **§10:** the file plan.
- **§11:** add the checkbox "While a habit is missed twice, Mức shows no `Tăng cường độ`."
- **§12:**
  - Reflection keeps only "values check-in, plateau card in context".
  - Refinements drops "Goldilocks feel rating".
  - "Charts of slips by feeling or time" becomes "out; the weekly review reports the week in sentences (§14.1)". Charts stay out.
- **§13.1:** the out-of-scope row "Charts of slips by feeling or time… v1.2" becomes "Out (§14.1)".

Every milestone ends green on `npm run check`: types, oxlint, both Vitest projects and the copy lint.

#### Acceptance checklist (browser at 390×844, light and dark; reduced motion where noted)

Set the device date to the named weekday before loading the demo, because the demo is built relative to today.

**Weekly review**

- [ ] **When the offer shows.** It appears in the foot of Ngày, under `Thêm thói quen mới`, on Sunday at 18:00 and on Monday at 08:00. It does not appear on Sunday at 10:00 or from Tuesday to Saturday. No tab, badge or dot ever marks the review.
- [ ] **`Để sau`.** The screen reader reads it as "Để sau, nhìn lại tuần". It hides the offer for the rest of that week, shows "Bạn vẫn có thể nhìn lại trong Bản thân.", and focus lands on `Thêm thói quen mới`.
- [ ] **Bản thân top row.** "Nhìn lại tuần" with "12/10 đến 18/10" (on Monday 19/10) appears at the top of Bản thân until the week is saved.
- [ ] **Which week R1 opens.** Monday to Saturday it opens last week. On Sunday it opens this week, with "Từ … đến hôm nay." At 00:40 on Monday with "Ngày mới bắt đầu lúc" 04:00 it is still Sunday's week.
- [ ] **Demo R1 on Monday: top of the screen.** It shows:
  - "Tuần trước bạn định thử: “Giãn cơ ngay khi thay quần áo”";
  - H5's backfill row with no `Để sau`. Answering it updates the habit lines;
  - under each identity, the identity row, a Mực tím strip of that week's strokes only, and "Tổng cộng n phiếu.".
- [ ] **Demo R1 on Monday: habits.**
  - H1 has a `Tăng cường độ` button, which opens the dialog over R1.
  - H4 reads "Hai lần theo lịch gần nhất đã lỡ. Mở để chọn cách làm nhẹ hơn.".
  - No habit line contains "trong 7", a percentage, a grade or a comparison with another week.
- [ ] **Demo R1 on Monday: plans.**
  - P2 reads "Đã tránh 2 lần trong tuần qua. Lúc lỡ: mệt sau giờ làm; vừa ăn tối xong. Kế hoạch cần chỉnh một chút." and opens B1.
  - P1 ends with "Đến lúc nhìn lại kế hoạch này." and opens B3 directly. B3's back returns to R1 at the same scroll position.
- [ ] **Leaving and coming back.** A habit row opens the habit sheet, and back returns to R1 with typed notes kept and the scroll restored.
- [ ] **`Xong` with nothing typed** saves the review and shows "Đã lưu lần nhìn lại.". It returns to where R1 was opened, the Ngày offer is gone, and no history row is added.
- [ ] **Back without saving.** Leaving R1 by back with nothing typed hides the Ngày offer for that week, and Bản thân still shows the top row. Opening R1 already hides it, so an app closed with R1 on screen does not bring the offer back.
- [ ] **A typed note.** Typing a note and leaving saves it. The week then appears under "Các lần trước". From the following week it reopens in notes mode: its notes are shown and editable, with no strip, no habit rows and no counts.
- [ ] **Old unsaved week.** A week that was never saved and is older than the review week redirects to Bản thân when opened by URL.

**Scorecard re-run**

- [ ] **Start from R1.** Demo R1 shows "Ngày bình thường" (the last run was 30 days ago). `Kể lại ngày bình thường` saves the review and opens S1 "Bước 1 trên 2". S1's back returns to R1.
- [ ] **S2.** It shows the current rating checked and no previous-run rating. `Bỏ qua` advances without changing anything.
- [ ] **`Giữ phần còn lại`** on entry 3 records a run and opens S3.
- [ ] **S3 exit.** "Xem thay đổi" records a run and shows S3. S3's `Xong` returns to where R1 (or Bản thân) was opened, never to R1, S1 or S2.
- [ ] **Demo history row.** "Ngày bình thường, {today−30}" shows:
  - "So với lần bạn kể lại ngày vào {today−41}.";
  - "Đánh giá đã đổi" with Ăn tối and Lên giường;
  - "Việc mới trong ngày" with Về đến nhà;
  - "Không còn trong ngày" with Xem điện thoại lúc ăn sáng;
  - "Thói quen mới gắn vào ngày" with two Mực tím squares;
  - "13 việc giữ nguyên như lần trước.";
  - no before or after count sentences.

  The baseline is not listed.
- [ ] **Matching and color.** A renamed entry is matched (a "Trước đây tên là …" line), and so is an entry deleted and re-added with the same text. Entries use no color beyond Mực and Chì.
- [ ] **Migration.** A v2 document with onboarding done gets a baseline run on first load and a `premigrate` backup, and nothing else on screen changes.

**Feel rating**

- [ ] **Toast asks.** On a weekday, checking demo H5 on its row shows "Đã ghi: Rót cốc nước để sẵn cạnh giường. Hôm nay bạn thấy cường độ này thế nào?" with three 44px choices on one line, also at 320px wide. Choices are Giấy on Mực with no violet. Row height does not change.
- [ ] **One ask a day.** Checking H4 right after H5 shows the plain toast, because there is one ask a day. Checking H1 never asks.
- [ ] **Choices.**
  - A tap marks a choice pressed and the toast stays open. A tap leaves no hold, Chrome on Android included, so the toast still goes at 10s. A key press on a focused choice holds it until focus leaves.
  - Tapping another choice changes it, and tapping the pressed one clears it.
  - `Hoàn tác` removes the check-in and the feel, and after undo the next check-off asks again.
- [ ] **Not asked again.** After asking once and being ignored, the same habit is not asked again for 7 days, or until its level changes. A habit created today is not asked for 7 days, even when it is shrunk in that week.
- [ ] **Habit sheet.**
  - Hôm nay (done) shows `Ghi cảm giác về cường độ này`. It opens already expanded when the toast asked today.
  - On H5 after one rating, Mức shows "Gần đây bạn thấy cường độ này vừa sức 1 lần." or the matching counts.
- [ ] **Mức advice in the demo.**
  - H1 shows "Bản 2 phút vốn nhẹ là đúng ý…" with `Tăng cường độ`.
  - H3 shows "Lần gần đây bạn thấy cường độ này nặng quá…" with only `Giảm cường độ`.
  - H4 (amber) never shows `Tăng cường độ` or an advice line.
  - No level changes without the dialog.
- [ ] **Same-day shrink.** Rating "Nặng quá" and then `Giảm cường độ` on the same day leaves no feel on the new level, and H4 checked after it gets the plain toast. The next day's check-off asks again.
- [ ] **Reduced motion.** With reduced motion the toast fades and nothing slides.

**Integration, data, quality**

- [ ] **Bản thân, About and Cài đặt.**
  - Bản thân shows "Nhìn lại" with "Kể lại ngày bình thường" and "Các lần trước".
  - About lists "Vừa sức" and "Nhìn lại". "Nhìn lại tuần" on the card opens R1, and the tool is hidden before any week is reviewable.
  - Cài đặt is unchanged.
- [ ] **Version mixing.**
  - A v1.1 tab left open goes read-only after the v1.2 tab saves.
  - A v1.2 backup imported into v1.1 shows "…phiên bản mới hơn…".
  - A v1.1 backup imported into v1.2 migrates with a baseline. The baseline is not a history row, and it is the "before" side of the next re-run.
- [ ] **Update toast.** It never appears on R1, S1 or S2.
- [ ] **Accessibility.** axe passes in both themes on R1 (both modes), S1, S2 and S3, on the habit sheet with the feel group open, and on the toast with choices. Every target is at least 44px, and violet buttons show the double focus ring.
- [ ] **Lint and layout.** `npm run test:run` passes the copy lint. At 320px wide there is no horizontal scroll.

**What the demo must show**

| Feature | Demo state |
|---|---|
| Weekly review | The foot offer from 17:00 on Sunday and all day Monday. The current week unsaved, the previous week saved with three notes, and its `next` quoted on R1. H5's backfill row inside R1. H1 with a `Tăng cường độ` button. H4 with the "Hai lần theo lịch gần nhất đã lỡ…" line. On Monday, P2 with both slip notes and "Kế hoạch cần chỉnh một chút.", and P1 opening B3 |
| Scorecard re-run | Re-run R1 (today−30) under "Các lần trước" with the diff in §14.3, the baseline R0 hidden, and `rerunDue` true so R1 offers the re-run |
| Feel rating | H5 asks on check-off. H4 asks on weekdays when it is the first ask of the day. H1 shows the light advice with `Tăng cường độ`. H3 shows the heavy shrink line. H4 shows amber only |

---

#### Rejected review points

- **Behaviour #9, "nothing checked on S2 until rated in this run".** Rejected in favour of UX #7, editDay behaviour. The compact list already shows every entry's current glyph, so unchecked radios hide nothing and only contradict that list. The anchoring the reviewer worried about came mainly from the "Lần trước" line, which is removed, and the old rating appears only on S3.
- **Behaviour #16, hiding the Ngày offer while the backfill block shows.** Rejected. The offer moved to the foot (UX #1), so it no longer competes with the backfill block, and R1 carries its own range-filtered backfill block above the habits, which satisfies "confirm before reflect". The Sunday wording fix is kept.
- **UX #4, "Nhịp trong tuần: {done} trong {n} lần theo lịch" and "Trong tuần: {n} lần".** Rejected in favour of behaviour #2 and #4. A 7-day denominator creates a perfect week to chase, and any weekly vote number in text becomes a number to beat. R1 says "Đã làm {n} lần trong tuần qua." and shows the week's votes only as strokes. UX #4's other point holds: "tuần này" was wrong on Monday, so every line uses "tuần qua".
- **UX #16, past weeks showing recomputed lines with totals counted to `to`.** Rejected in favour of behaviour #1. Even frozen numbers turn the history list into a grade history, so a past week reopens with its notes only.
- **UX #27, a single "Lần này: …" count sentence on every S3.** Rejected in favour of behaviour #8. "Lần này" invites comparison with the last run. The count sentence appears only on the first-run view, as in O5.
- **UX #9, carrying the shorter 14-day upgrade path into §2, §4 and §11.** Moot. Behaviour #10 removes the shorter path, so the 21-day gate stands everywhere. Only the missedTwice change to `Tăng cường độ` goes into §4 and §11.
- **UX #22, keeping `unconfirmed(n)` as a habit sub sentence.** Not adopted. R1 now renders the actual unanswered rows above the habits (UX #23), so a count of them would repeat the block.
- **UX #20, the 17:00 threshold also gating the Bản thân top row on Sunday.** Not applied. The threshold only governs the pushed offer. A user who opens Bản thân on Sunday morning can pull the review.
---

## 15. Plain-language pass (2026-10-22)

The wording in `src/copy/vi/*.ts`, together with the sentence builders in `src/copy/sentences.ts`, `src/copy/reviewLines.ts` and `src/copy/format.ts`, is now the source of truth for every user-facing string. Strings quoted in §4 to §14 may differ from what the app shows. Where they differ, the copy file wins, and the spec text still describes the behaviour, the placement and the length budget.

The pass rewrote 187 strings so that an ordinary adult who has not read the book or this spec understands each one on first read, from the screen it sits on. It removed book terms used bare ("tín hiệu", "đòn bẩy", "Vòng thói quen"), spec labels ("Nhịp", "Mức"), coined labels ("chỗ gắn", "việc gắn vào"), calques, and lines that were false in some states (for example "bản 2 phút" after an upgrade, "Mỗi ngày" on a non-daily schedule, and a promised undo copy that no screen restores). Keys, exported names and function signatures are unchanged, so no behaviour changed. The §10 copy lint is unchanged. The §14.8 demo lines that `copy.test.ts` pins now read "Đã tránh 2 lần trong tuần qua. Lúc lỡ làm: mệt sau giờ làm; vừa ăn tối xong. Hai lần gần đây đều lỡ làm. Mở để chỉnh kế hoạch." for P2 and "Hai lần gần đây đều lỡ. Mở để chọn cách làm nhẹ hơn." for H4.

Each concept now has one name across all screens:

| Concept | Names retired | Name from now on | Why |
|---|---|---|---|
| Vote (one done check-in, drawn as one stroke) | bare "phiếu", "Phiếu cho:", bare counts | "phiếu". The About card says "phiếu bầu" once. A screen that does not explain it writes "phiếu cho người …", and a count always carries its unit ("3 phiếu trong 4 tuần"). Since 2026-10-24 the screens count in "lần" instead (Ngày's "{n} lần", Bản thân's big number, "+1 lần là người …"): the word read as strange to the owner. "Phiếu" stays in About, where the metaphor is explained, and in the wizard and R1 until they are reworked. Break-plan surfaces count in "lần". | It is the central metaphor, so it stays. A bare "phiếu" reads as a ticket or a form. |
| Starting two-minute version | "Phiên bản 2 phút", "Phiên bản 2 phút hiện tại", "Phiên bản nhỏ" | "bản 2 phút", defined in `wizard.tiny.sub` and the "hai-phut" card, used only for the first level | "phiên bản" also names app versions, and after an upgrade the level is no longer two minutes. |
| Current level | "Mức", "Mức mỗi ngày", "Mỗi ngày:", "Phiên bản 2 phút hiện tại", "Mức mỗi lần" and "Hiện tại: …" (2026-10-24) | "Cường độ" (habit sheet page, R1), "Cường độ bây giờ" (edit label), "Bây giờ" over the current level; "cường độ này" in running text; plain wording on Ngày ("chỉ cần làm như mọi lần") | The user asked for a Vietnamese word for intensity; "mức" alone read as a measure, not as how much to do. |
| Raise the level | "Nâng mức", "Nâng lên một chút" (2026-10-24) | "Tăng cường độ" (habit sheet and R1); "tăng một chút" in advice lines | It pairs with "Giảm cường độ". |
| Lower the level | "Thu nhỏ lại", "thu nhỏ" (2026-10-24) | "Giảm cường độ" (habit sheet, amber block, R1, W-tiny) | "Thu nhỏ lại" read as shrinking a picture; the user asked for "giảm cường độ". |
| Full behaviour | "Phiên bản đầy đủ", "mức sau này" | "khi đã quen" | The sheet and the review card already say "Khi đã quen: …". |
| Anchor | "việc gắn vào", "Thói quen gắn vào", "chỗ gắn", "Đổi việc gắn vào", "Theo việc gắn vào" | noun "việc ngay trước"; verb "gắn sau"; button "Gắn sau việc khác"; time reset "Theo giờ việc ngay trước" | "việc gắn vào" can mean the habit or what it follows, and "chỗ gắn" sounds like a place. |
| Cue | "tín hiệu" in every form | No noun in the UI. Good habits: row label "Lúc bắt đầu", and in sentences "việc ngay trước … nhắc bạn bắt đầu". Plans: "Ngay trước: …", "thứ gợi ra việc này" for visible reminders, "Lúc đó" for a slip note. | The book term is never explained, and "không có tín hiệu" reads as "no phone signal". |
| Habit loop section | "Vòng thói quen", "Tín hiệu và nhu cầu" | Habit sheet: "Thói quen này diễn ra thế nào". Plan sheet and B2: "Điều gì dẫn tới việc này". | Each heading says what its rows hold. |
| The four laws for a good habit | "Bốn đòn bẩy", "Làm cho dễ thành công" | "Cách để dễ giữ thói quen" (About card, habit sheet, T1c, wizard disclosure); field names Dễ thấy, Hấp dẫn, Dễ làm, Thỏa mãn stay | "đòn bẩy" cannot be decoded without the book, and the same fields had three names. |
| The four inverted laws in a plan | "đòn bẩy", "bốn đòn bẩy", "làm ngược bốn đòn bẩy" | "cách bớt"; lever names Khó thấy hơn, Kém hấp dẫn hơn, Khó làm hơn, Kém thỏa mãn hơn stay | The plan sheet already heads the four rows "Cách bớt". |
| Missed habit vs plan slip | "ghi lỡ", "Lúc lỡ", "Hai lần theo lịch gần nhất đã lỡ", "Đã lỡ hai lần theo lịch gần nhất" | Good habit: "lỡ", and the two-miss line always opens "Hai lần gần đây đều lỡ.". Plan slip: "lỡ làm" ("Hôm nay lỡ làm", "Lúc lỡ làm", "Hai lần gần đây đều lỡ làm."). | R1 and Ngày show both meanings side by side. |
| Day with no scheduled time | "không theo lịch" | "không có lịch" | "không theo lịch" can be heard as "I am off schedule". |
| Identity statement | bare "người", "Một người khác…", "Người này" | câu "Tôi là người…" ("câu này" later on the same screen); "người {statement}" only next to the statement itself | A bare "người" reads as another human being. |
| Recent consistency | "Nhịp gần đây" | no label: "Gần đây đã làm n trong m lần theo lịch", "Đã làm n lần trong 7 ngày qua" | "Nhịp" is a spec word. |
| Weekly look-back history | "Các lần trước" | "Các lần nhìn lại trước" | The disclosure lacked its noun. |
| Re-told ordinary day | "Ngày bình thường, {date}" | "Kể lại ngày bình thường" | The history row uses the words of the row that starts a retelling. |
| Tabs named inside sentences | "trong Ngày", "từ Ngày", "trong Bản thân", "Về Ngày" | "ở mục Ngày", "ở mục Bản thân", "Về mục Ngày"; sections inside a screen are "nhóm" ("nhóm Đã cất") | "trong Ngày" reads as "during the day". |
| Event entry | "Đây là việc xảy ra với tôi" | "việc tự xảy ra" | "xảy ra với tôi" sounds like a mishap. |
| Neutral rating "=" | "không ảnh hưởng" | "không giúp cũng không cản" | The O5 summary uses the words on the button just tapped. Since 2026-10-25 its tiles say "= Bình thường" (`today.entry.ratingShort`), and the hidden sentence read with them keeps the button's words. |
| Resume a paused habit | "bật lại" | "Tiếp tục" | The pause dialog named a control that does not exist. |
