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
| Inversion of the four laws (breaking bad habits) | "Về phương pháp" card (concept only) in v1. Full flow D in v1.1 | concept v1, tool v1.1 |
| Habit contract, accountability partner | Flow D step 8 | v1.1 |
| Avoidance tracking | Flow D step 11 | v1.1 |
| Goldilocks rule / feel rating | Not in UI | v1.2 |
| Weekly review, Scorecard re-run diff | Not in UI | v1.2 |
| Decisive moments, social norms, experiments | Not in UI | later |

---

## 3. Navigation and routes

Routing uses **wouter 3.13 with `useHashLocation`**, with no query strings.
- Bottom tab bar on `/`, `/identities` and `/settings` only: **Ngày**, **Bản thân**, **Cài đặt**.
- Onboarding, wizard and about screens are full-screen with no tab bar.
- Sheets are routes rendered over `TodayScreen` as `<dialog>`. Every sheet is a history entry: browser back, Android back and iOS swipe-back close the top layer first.
- A sheet opened by a deep link with no in-app history closes with `navigate('/', { replace: true })`.

| Route | Screen | Guard |
|---|---|---|
| `#/onboarding` | O1 Chào | Shown when `progress.onboardingStep !== 'done'` and the step is `welcome` |
| `#/onboarding/list` | O2 Kể lại một ngày | |
| `#/onboarding/identity` | O3 Bạn muốn trở thành người như thế nào | |
| `#/onboarding/rate` | O4 Đánh giá từng việc | |
| `#/onboarding/summary` | O5 Đây là một ngày của bạn | |
| `#/` | T1 Ngày của bạn | If `onboardingStep !== 'done'`, redirect to that step's route |
| `#/entry/:id` | T1a Entry sheet (over T1) | Unknown id → `/` |
| `#/habit/:id` | T1b Habit sheet (over T1) | Unknown id → `/` |
| `#/habit/:id/edit` | T1c Edit habit (full screen) | |
| `#/new/:step` | W Wizard: `identity`, `behavior`, `tiny`, `anchor`, `review` | No draft → `/`. Ratings neither finished nor deferred → `/onboarding/rate`. A step not in `visibleSteps(draft)` → first visible step |
| `#/identities` | T2 Bạn đang trở thành | |
| `#/identities/:id` | T2a Identity detail | |
| `#/settings` | T3 Cài đặt | |
| `#/settings/import` | T3a Khôi phục từ tệp | |
| `#/edit-day` | T4 Sửa ngày bình thường (reuses the list pass) | |
| `#/edit-day/rate` | T4a Đánh giá lại (reuses the rate pass) | |
| `#/about` | A Về phương pháp (card list) | |
| `#/about/:card` | A1 One card | |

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

### O1 Chào (`#/onboarding`)

```
┌──────────────────────────────────────────────┐
│                                              │
│ Bắt đầu từ chính ngày của bạn                │  Câu hỏi 28/38 600
│                                              │
│ Trước khi thêm thói quen mới, hãy xem một    │  Thân
│ ngày bình thường của bạn đang có những gì.   │
│ Mất khoảng 3 phút.                           │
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
│ [        Kể lại một ngày của tôi           ] │  primary
│ Khôi phục từ tệp                             │  text button
│ Xem thử với dữ liệu mẫu                      │  text button
└──────────────────────────────────────────────┘
```

- **iOS block.** It is shown when `isIOS && !navigator.standalone && !matchMedia('(display-mode: standalone)').matches`.
  - While it is shown, the primary button is replaced by a text button "Tôi vẫn dùng trong Safari".
  - Tapping that link hides the block and restores the primary button.
- **"Khôi phục từ tệp"** opens `#/settings/import` in onboarding mode. A successful import sets `onboardingStep = 'done'` and lands on `/`.
- **"Xem thử với dữ liệu mẫu"** switches to the demo profile and lands on `/`.
- **"Kể lại một ngày của tôi"** creates the bookends (see O2) and sets `onboardingStep = 'list'`.

### O2 Kể lại một ngày (`#/onboarding/list`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                                   │
│ ▬▬▬▬▬▬▬▬▬▬▬▬▬▬··························     │  progress "Bước 1 trên 3"
│ Kể lại một ngày bình thường, từ lúc thức dậy │  28/38
│ Chỉ ghi lại, chưa cần đánh giá. Mỗi dòng một │  Phụ
│ việc. Mỗi chỗ nối giữa hai việc là một chỗ   │
│ có thể gắn thói quen mới.                    │
│                                              │
│ 06:30  Thức dậy                              │  bookend (role wake)
│ 06:45  Đánh răng                             │
│        Pha cà phê                            │
│ 07:30  Ăn sáng                               │  ← caret row highlighted
│   Đang thêm sau: Ăn sáng                     │  Phụ, Mực tím
│ 23:00  Đi ngủ                                │  bookend (role sleep)
│ 4 việc                                       │
│ [          Xong, tôi đã kể hết            ]  │
├──────────────────────────────────────────────┤
│ Gợi ý để nhớ lại:                            │
│ (Ra khỏi nhà)(Uống cốc nước)(Tắm)(Ăn sáng) → │  1 row, horizontal scroll
│ [ Việc tiếp theo, ví dụ: Đánh răng        ]  │  input 17px, pinned
│ Nhớ giờ thì gõ luôn: 6h45 đánh răng          │
└──────────────────────────────────────────────┘
```

**Behavior**
- **Bookends.** On entering, two entries are created:
  - "Thức dậy" with role `wake`, time 06:30, order 1000;
  - "Đi ngủ" with role `sleep`, time 23:00, order 1_000_000.
  - They cannot be deleted or moved. Tapping either one edits its label and time.
- **Input.** `enterkeyhint="next"`. Enter calls `parseTimedLine` then `addEntry` after the caret, clears the field and keeps focus. Empty input plus Enter does nothing.
- **Caret.** It starts after the wake entry. After each add, it moves to the new entry.
- **Tapping a row** expands it in place (row height grows, focus moves into it) with 44px text buttons: `Sửa`, `Lên`, `Xuống`, `Thêm sau việc này`, `Xóa`.
  - `Thêm sau việc này` moves the caret.
  - `Sửa` turns the label into an input and adds a time input and a schedule segmented control (`Hằng ngày | Ngày làm việc | Cuối tuần | Chọn ngày`).
  - There is no long-press and no drag anywhere in the app.
- **Chips.** One horizontally scrolling row. The set follows the caret's time of day: the caret entry's time, or the last known time above it. Morning is before 11:00, work is 11:00 to 17:00, evening is after 17:00. Chips already added are hidden. Tapping a chip adds it after the caret with its defaults.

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

- **Compound detection.** When the new label contains " và ", " rồi " or ",", an inline prompt appears under the new row:
  - Text: "Tách thành 2 việc: “Dậy” và “đánh răng”?" (the second part is capitalized when stored).
  - Buttons: `Tách`, `Giữ nguyên`. Helper: "Mỗi việc riêng là một chỗ có thể gắn thói quen mới."
- **Out-of-order time.** When the new or edited entry's time comes before a timed entry above it (by `dayRel`):
  - Prompt: "07:30 đang đứng sau 08:15. Chuyển lên đúng chỗ?"
  - `Chuyển` runs `placeByTime`. `Giữ` keeps the order.
  - At most one prompt shows at a time; the compound prompt wins.
- **Counter.** "{n} việc", which excludes the bookends.
- **Gentle hint** under the counter when there are fewer than 8 entries: "Một ngày thường có 10 đến 20 việc như vậy. Việc nhỏ cũng tính: tắt báo thức, rót nước."
- **Primary button** "Xong, tôi đã kể hết". It needs at least 3 entries besides the bookends. Tapped too early, it shows "Thêm ít nhất 3 việc nữa để tiếp tục."
  - On success: `finishListing`, `onboardingStep = 'identity'`.
- **Persistence.** Every add saves (debounced). Reopening the app resumes this screen with all entries.

### O3 Bạn muốn trở thành người như thế nào (`#/onboarding/identity`)

- Progress "Bước 2 trên 3".
- **Title:** "Bạn muốn trở thành người như thế nào?"
- **Body:** "Một câu thôi. Câu này dùng để đánh giá từng việc ở bước sau. Sửa lại lúc nào cũng được."
- **Field:** fixed prefix label **Tôi là người** followed by an input. Placeholder "đọc sách".
- **Chips** (one row): "đọc sách", "giữ sức khỏe", "ngủ đủ giấc", "viết code cẩn thận", "học điều mới mỗi ngày", "có mặt cho gia đình". Tapping one fills the input.
- **Outcome warning** (when `looksLikeOutcome` fires on blur or on Tiếp):
  - Text: "Câu này nghe giống một kết quả. Thử viết về người làm được điều đó, ví dụ: “Tôi là người vận động mỗi ngày”."
  - Buttons: `Viết lại`, `Giữ câu này`.
- **Collapsed link** "Thêm kết quả mong muốn (không bắt buộc)" reveals a field with placeholder "giảm 5 kg trước Tết".
- **Link** "Thêm một người nữa" adds a second field, up to 3.
- **Primary** "Tiếp". With an empty statement it shows "Viết vài chữ sau “Tôi là người”, hoặc chọn Để sau."
- **Text button** "Để sau" skips. The rating question then uses the fallback.
- **On Tiếp:** `upsertIdentity` for each statement, `progress.identityAt`, `onboardingStep = 'rate'`.

### O4 Đánh giá từng việc (`#/onboarding/rate`)

```
┌──────────────────────────────────────────────┐
│ ‹ Quay lại                    Việc 5 trên 14 │
│ ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬··········      │  "Bước 3 trên 3"
│ Việc này có giúp bạn trở thành người bạn     │  22/30 600, sticky
│ muốn không?                                  │
│ Tôi là người đọc sách                        │  Phụ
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

- **Question.** With an identity: "Việc này có giúp bạn trở thành người bạn muốn không?", with identity lines below joined by `identityLine`. With no identity: "Về lâu dài, việc này có giúp bạn không?"
- **First-time note** (shown above the list until the first rating): "Không có đúng sai. Cùng một việc có thể tốt với người này và không tốt với người khác."
- **The three buttons** stay fixed in the bottom zone. A tap calls `rateEntry` and auto-advances after 200ms (immediately under reduced motion). The compact list scrolls the focused row to 40% height.
- **Text buttons:**
  - `Quay lại` moves focus to the previous row so it can be re-rated.
  - `Bỏ qua` leaves `rating: null` and advances.
  - `Thêm lý do` opens an inline input "Vì sao?" on the focused row.
  - `Không phải ngày nào cũng có?` opens an inline schedule segmented control for the focused row.
- The rating buttons form a `radiogroup` with the accessible name of the question. Each radio's name is its label text. The glyphs are `aria-hidden`.
- **End of list.** The primary button "Xem tổng kết" replaces the three buttons.
- **Header link** "Để sau" sets `finishRating` with the unrated entries left null.
- **On finish:** `progress.ratedAt`, `onboardingStep = 'summary'`.

### O5 Đây là một ngày của bạn (`#/onboarding/summary`)

```
┌──────────────────────────────────────────────┐
│ Đây là một ngày của bạn                      │
│ 4 việc có giúp, 4 việc đi ngược,             │  Câu nối 20/30
│ 6 việc không ảnh hưởng.                      │
│ Chưa cần thay đổi gì. Nhìn rõ mình đang làm  │
│ gì đã là bước đầu.                           │
│                                              │
│ Gắn một thói quen nhỏ vào ngày của bạn       │  Mục 17/24 600
│ Thói quen mới sẽ đi ngay sau một việc bạn    │
│ vẫn làm mỗi ngày. Chọn một chỗ:              │
│                                              │
│ Pha cà phê                                 › │  48px+ rows, no card
│ Ngày nào cũng có, đã là việc có giúp bạn.    │
│ Đánh răng                                  › │
│ Ngày nào cũng có.                          › │
│ Chuông báo thức reo                        › │
│ Ngày nào cũng có, tự xảy ra, không cần nhớ.  │
│                                              │
│ [            Xem ngày của tôi              ] │  secondary style
└──────────────────────────────────────────────┘
```

- **Counts.** `ratingCounts` in that sentence form. When some entries are unrated, a final clause is added: ", {n} việc chưa đánh giá".
- **The `›` glyph.** It is a disclosure chevron on list rows, not on buttons.
- **Suggestions.** `rankFirstHabitAnchors(data, 3)`. Tapping one calls `startDraft({ anchor })` and navigates to the first visible wizard step.
- **No suggestions.** When nothing is eligible, the section shows "Chưa có việc nào diễn ra mỗi ngày. Bạn có thể đổi lịch của một việc trong Sửa ngày." and the button.
- **"Xem ngày của tôi"** is a secondary button: Trang fill, 1px Mực tím border, Mực tím text.
- **Leaving this screen either way** sets `onboardingStep = 'done'` and `firstHabitPromptAt`, and calls `navigator.storage?.persist?.()` once.

### T1 Ngày của bạn (`#/`)

**Geometry at 390px, right-handed.**

| Element | Position |
|---|---|
| Time column | x16–56, right-aligned, fixed-width box, 14/20 with `tabular-nums` |
| Spine | x68, 2px, `--color-spine`, `aria-hidden` |
| Entry node | 10px filled Chì circle centred on the spine. Hollow when not scheduled today |
| Entry label | x84–326, Thân 16/24 500, max 2 lines, then ellipsis |
| Rating glyph | column x334–374, 16px glyph centred at x354, Chì, `aria-hidden` |
| Habit branch | from the spine to x88 (12px curve), then a 6px Mực tím square node at x88 |
| Chain connector | habits chained after a habit share the column; a vertical 2px Mực tím connector at x88 joins them. No indent at any depth |
| Habit label | x100–318, Thân 16/24 600, Mực |
| Habit lines | the lines under the label start at x100, max width 218px |
| Check control | visible 28px at centre x352; hit area 48×48 at x328–376 |
| Label hit area | x84–320, which opens the habit sheet. The 8px gap to the check hit area is dead space |

**Left-handed mode** (`settings.handedness = 'left'`) mirrors only the check control: it moves into the time column (visible centre x36, hit area x12–60). Habit rows show no time. Nothing else moves.

**Habit row height budget.** A row is the label plus at most 3 lines:
- **Line A (place line).** "ở bàn ăn." When a bundle exists and today is not done, it reads "ở bàn ăn. Sau đó được: lướt tin 5 phút". After check-off it becomes "Giờ bạn được: lướt tin 5 phút" in Mực. For 3s after check-off it is replaced by "+1 phiếu cho người đọc sách" in Mực tím, which is also announced through `role=status`.
- **Line B (tally strip),** 24px.
- **Line C (rhythm line or the amber block).** The amber block may use up to 4 lines of text plus a row of buttons. It is the only exception, and it is shown only in `missedTwice`.
- **Task line.** Pending one-time tasks show on line C only when there is no rhythm line: "Chuẩn bị một lần: đặt sách lên bàn ăn" with a 44px checkbox.

```
┌──────────────────────────────────────────────┐
│ Thứ Năm, 22 tháng 10                         │  Phụ, Chì
│ Tôi là người đọc sách, người giữ sức khỏe    │  22/30 600
│ và người viết code cẩn thận.                 │
│                                              │
│ Hôm qua chưa ghi: Hỏi vợ một câu về ngày     │  backfill block, no box
│ [ Đã làm ] [ Nghỉ có lý do ] [ Không làm ]   │  44px secondary buttons
│ Để sau                                       │
│                                              │
│ 06:30 ●  Chuông báo thức reo              =  │
│       │                                      │
│ 06:32 ●  Lướt điện thoại trên giường      −  │
│       │                                      │
│ 06:50 ●  Đánh răng                        +  │
│ 07:00 ●  Pha cà phê                       =  │
│       ╰─■ Mở sách, đọc 1 trang  mới     ◯    │  pending
│         │ ở bàn ăn. Sau đó được: lướt        │
│         │ ▢▢▢▢▢ ▢▢▢ ⊏  23 phiếu              │  tally strip on ô-li
│         ■ Viết 1 dòng vào sổ            ◎    │  chained, pending after a miss
│           ở bàn ăn                           │
│           Hôm qua lỡ một lần, chuyện bình    │
│           thường. Hôm nay bản 2 phút là đủ.  │
│ 07:15 ●  Ăn sáng cùng gia đình            +  │
│ ───────── Bây giờ 07:40 ──────────────────── │  Mực tím 1px + label
│ 07:45 ●  Chạy xe đi làm                   =  │
│       ┊  5 việc khác                         │  collapsed run, 48px
│       ┊  5 tiếng                             │  compressed gap
│ 18:30 ●  Về đến nhà                       =  │
│       ╰─■ Trải thảm, giãn cơ 1 động tác ◯    │
│           ▢▢▢ ⊏  14 phiếu                    │
│           Đã lỡ hai lần theo lịch gần nhất.  │  amber block
│           Thường là do một trong hai điều:   │
│           thói quen đang hơi khó, hoặc tín   │
│           hiệu chưa đủ rõ.                   │
│           [ Thu nhỏ lại ] [ Đổi việc gắn vào]│
│           [ Tạm dừng ]                       │
│           Giữ nguyên, hôm nay tôi làm        │
│ 23:30 ●  Đi ngủ                           −  │
│ ░░░░░░░ Ngủ, khoảng 7 giờ ░░░░░░░░░░░░░░░░░░ │  8% Chì tint band, 56px
│                                              │
│ Thêm thói quen mới                           │  secondary button
│        ┌──────────────────────────────┐      │
│        │ Tiếp theo: Mở sách, còn 3    │      │  jump pill, thumb zone
│        └──────────────────────────────┘      │
├──────────────────────────────────────────────┤
│    Ngày          Bản thân          Cài đặt   │
└──────────────────────────────────────────────┘
```

**Tally glyph in the wireframe.** `▢` is a full group (four sides plus a diagonal) and `⊏` is a partial group. The real UI draws them in SVG.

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
- Date line "Thứ Năm, 22 tháng 10".
- Identity line from `identityLine(activeIdentities)`; tapping it goes to `/identities`. With no identity the line is omitted.
- There is no Scorecard tally and no counts in the header.

**Blocks above the timeline,** in this order, each shown only when relevant:
1. **Storage warning** (persistent). When `storageKind === 'memory'`: "Dữ liệu hiện chỉ được giữ trong lúc ứng dụng còn mở. Hãy sao lưu ra tệp trước khi đóng." with `Sao lưu ra tệp`. When `saveState === 'error'`: "Chưa lưu được thay đổi gần nhất. Hãy sao lưu ra tệp để giữ dữ liệu." with `Sao lưu ra tệp`. When `storageKind === 'localstorage'` (IndexedDB did not open, so this session saves to the fallback): "Trình duyệt chưa mở được kho dữ liệu chính, nên thay đổi đang được lưu tạm ở chỗ khác. Hãy sao lưu ra tệp để giữ dữ liệu." with `Sao lưu ra tệp`. Only one shows, in that order. In the demo the backup still saves the real data (`exportBackup` never saves the sample), and the warning adds "Tệp sao lưu tạo từ đây chứa dữ liệu thật của bạn, không có dữ liệu mẫu." A save that starts failing mid-session also raises the save-error text as a toast with `Sao lưu ra tệp`, after any toast with actions that is showing (a check-off and its `Hoàn tác`) has gone.
2. **Demo banner.** "Bạn đang xem dữ liệu mẫu." with `Thoát dữ liệu mẫu`.
3. **Draft resume.** "Bạn đang thêm dở: {twoMinute or behavior or 'một thói quen mới'}" with `Làm tiếp` and `Bỏ nháp`. `Bỏ nháp` opens a dialog "Bỏ thói quen đang thêm dở?" with `Bỏ` and `Giữ`.
4. **Backfill block** (see Flow C). Hidden when there are no pending confirmations or when `progress.backfillDismissedOn === today`.
5. **Empty state.** When there are no active habits: "Chưa có thói quen mới nào. Chạm vào một việc bạn làm mỗi ngày, rồi chọn “Thêm thói quen sau việc này”." with a secondary button `Gợi ý chỗ gắn`, which opens a sheet with the same list as O5.

**Timeline items** come from `buildTimeline` (§8):
- An entry row is one button that opens `/entry/:id`. Its accessible name is "06:50, Đánh răng, đánh giá: có giúp". An entry not scheduled today has its label in Chì and the name ends ", hôm nay không có".
- A habit row's accessible name is "Sau khi pha cà phê: Mở sách, đọc 1 trang".
- The check button carries `aria-pressed` and the name "Đã làm: Mở sách, đọc 1 trang".
- Prep lines show under their earlier entry in Phụ Chì: "Chuẩn bị: kẹp sẵn bút chì vào trang đang đọc". They have no control.
- **Now line.** "Bây giờ 07:40", shown only when bracketed (§8.3).
- **Compressed gap.** For gaps over 120 minutes: a dotted spine segment with the label "5 tiếng" in Phụ Chì.
- **Collapsed run.** "{n} việc khác" (48px row). Tapping expands it for the session.
- **Sleep band.** Shown when both bookend times are known.
- **"Thêm thói quen mới"** at the foot: `startDraft({})`, then the wizard.

**Jump pill**
- Fixed above the tab bar, centred, with Trang background, 1px Chì 30% border and `--shadow-sheet`. The pill and sheets are the only shadowed surfaces.
- Text: "Tiếp theo: {twoMinute, truncated to 18 chars}, còn {n}". Hidden when no habit is pending today.
- A tap scrolls the next pending habit to 40% of the viewport and moves focus to its check button.

**On open, or when the logical day changes:** scroll so that `nextUp` is at 40% height. If nothing is pending, scroll to the now line. If there is no now line, start at the top. The scroll is instant under reduced motion.

**Toast.** Bottom, above the pill, `role=status`, 5s:
- After check-off: "Đã ghi: Mở sách, đọc 1 trang" with `Làm nhiều hơn` and `Hoàn tác`.
- After `Làm nhiều hơn`: "Đã ghi là làm nhiều hơn. Mức mỗi ngày vẫn là bản 2 phút."
- Re-tapping a done check undoes it directly, with the toast "Đã bỏ đánh dấu" and `Hoàn tác`.
- Check-off never changes row height. Line A swaps text inside a fixed line box.

**Backup reminder row.** Shown at the foot when `lastExportAt` is more than 14 days ago (or never), there are at least 10 check-ins, and `backupReminderDismissedOn !== today`. Copy: "Dữ liệu chỉ nằm trên máy này. Lần sao lưu gần nhất: {chưa có | 16 ngày trước}." with `Sao lưu ra tệp` and `Để sau`.

### T1a Entry sheet (`#/entry/:id`)

Bottom `<dialog>`, max height 90dvh, 20px top radius, Trang background, `--shadow-sheet`. Closing returns to the same scroll position.
- **Title:** the label (Tiêu đề 22/30).
- **Primary:** `+ Thêm thói quen sau việc này`. Hidden for `role: 'sleep'`. When ratings are neither finished nor deferred, it shows "Đánh giá ngày của bạn trước đã." and links to `/edit-day/rate`.
- **Fields,** each saved on blur through `updateEntry`:
  - Tên việc (text).
  - Đây là việc xảy ra với tôi (switch, sets `kind: 'event'`), with the helper "Ví dụ: chuông báo thức reo, hết giờ làm."
  - Khoảng mấy giờ (`<input type="time">`, optional; triggers the out-of-order prompt).
  - Kéo dài khoảng (number, in phút, optional).
  - Ở đâu (text).
  - Diễn ra (schedule segmented control; `Chọn ngày` reveals the day chips T2 T3 T4 T5 T6 T7 CN).
  - Đánh giá (3 radios: Có giúp / Không giúp, cũng không cản / Đi ngược), plus Vì sao? (text).
  - Lúc này thường vội (switch).
- **Order:** `Lên`, `Xuống`. Disabled for bookends, and the wake entry stays first.
- **`Xóa việc này`.** Hidden for bookends.
  - With no dependents, it archives the entry and shows the toast "Đã xóa “{label}”" with `Hoàn tác`.
  - With dependents (`ANCHOR_HAS_DEPENDENTS`), a dialog appears: "Có {n} thói quen đang gắn sau “{label}”. Chuyển sang gắn sau việc nào?" It shows the default `suggestReanchor` as a selected row and `Chọn việc khác`, which expands the full entry list, then `Chuyển và xóa` and `Hủy`.
- **Link** "Vì sao cần ghi lại ngày?" opens `#/about/nhin`.

### T1b Habit sheet (`#/habit/:id`)

```
┌──────────────────────────────────────────────┐
│ ───                                          │  grabber
│ Sau khi pha cà phê, tôi sẽ mở sách, đọc 1    │  Câu nối 20/30 500
│ trang ở bàn ăn.                              │
│                                              │
│ Phiếu cho người đọc sách                     │  Mục
│ ┌ô-li┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬──┬┐  │  ô-li grid, 12-week block
│ │ ▢ ▢ ▢ ▢ ⊏                                │  │
│ └───────────────────────────────────────────┘│
│ Tổng cộng 23 phiếu                           │  Thân 600
│ Nhịp gần đây: 24 trong 30 lần theo lịch      │  Phụ
│ Đã quay lại ngay sau khi lỡ: 2 lần           │  Phụ
│                                              │
│ Hôm nay                                      │
│ [   Đã làm   ]  Hôm nay nghỉ                 │
│                                              │
│ 5 tuần gần đây                               │
│  T2  T3  T4  T5  T6  T7  CN                  │
│  ●   ●   ●   ◉   –   ●   ●                   │
│  ●   ○   ●   ●   ●   ●   ●                   │
│  …                                           │
│                                              │
│ Mức                                          │
│ Mỗi ngày: Mở sách, đọc 1 trang               │
│ Khi đã quen: Đọc sách 20 phút                │
│ [ Thu nhỏ lại ]                              │
│                                              │
│ Vòng thói quen                               │
│ Tín hiệu: sau khi pha cà phê, ở bàn ăn,      │
│ thấy cuốn sách                               │
│ Mong muốn: Thêm                              │
│ Hành động: mở sách, đọc 1 trang              │
│ Phần thưởng: gạch chân câu thích nhất        │
│                                              │
│ Bốn đòn bẩy                                  │
│ Dễ thấy     Đặt sách lên bàn ăn         Sửa  │
│ Hấp dẫn     Sau đó được: lướt tin 5 phút Sửa │
│ Dễ làm      Thêm                             │
│ Thỏa mãn    Gạch chân câu thích nhất    Sửa  │
│                                              │
│ Chuẩn bị một lần                             │
│ [✓] Đặt sách lên bàn ăn từ tối hôm trước     │
│                                              │
│ Đổi việc gắn vào   Đổi lịch   Sửa            │  text buttons, 44px
│ Tạm dừng   Thôi thói quen này                │
│ Vì sao lại là 2 phút?                        │
└──────────────────────────────────────────────┘
```

**Tally block.** Strokes from the last 84 days (12 weeks) for this habit, laid out with `tallyLayout(count, width, 'block')`. The total always shows below it.

**Counts**
- "Nhịp gần đây: {done} trong {scheduled} lần theo lịch" comes from `recent()` and is hidden when scheduled is 0.
- "Đã quay lại ngay sau khi lỡ: {n} lần" is hidden when n is 0.

**Hôm nay**
- `pending`: primary-size secondary button `Đã làm`, plus text button `Hôm nay nghỉ`. The latter opens chips `Ốm`, `Nghỉ có chủ đích`, `Đi xa, không có tín hiệu`, `Lý do khác`, then toasts "Đã ghi: nghỉ hôm nay. Không tính là lỡ."
- `done`: "Đã làm hôm nay." plus text button `Hôm nay làm nhiều hơn`, a toggle that sets size `more`, and `Bỏ đánh dấu`.
- `skipped`: "Hôm nay nghỉ: {reason}." plus `Bỏ ghi nghỉ`.

**Calendar**
- 5 weeks, Monday first. The header is T2 T3 T4 T5 T6 T7 CN.

| Cell | Shape |
|---|---|
| done (`twoMinute`) | Filled dot |
| done (`more`) | Filled dot with an outer ring |
| missed (confirmed or implicit) | Hollow ring |
| unconfirmed | Dashed ring |
| skipped | Short dash |
| not scheduled, paused, before start | Blank |
| today | Underlined |

- Cell labels follow the pattern "Thứ Ba 21/10: đã làm". The words are đã làm, làm nhiều hơn, không làm, chưa ghi, nghỉ, không theo lịch.
- Cells within `isLoggable` are 44px buttons. A tap opens a small menu: `Đã làm`, `Nghỉ có lý do`, `Không làm`, `Chưa ghi`.

**Mức**
- "Mỗi ngày: {currentLevel.text}" and "Khi đã quen: {behavior}".
- `Thu nhỏ lại` is always visible. It opens a dialog "Nhỏ hơn nữa là gì?" with placeholder "Ví dụ: chỉ lấy sách ra khỏi giá", then `Lưu` and `Hủy`. Saving shows the toast "Đã thu nhỏ. Từ hôm nay, mức này là đủ."
- **Upgrade** (only when `upgradeEligibility.eligible`):
  - Line: "Bạn đã làm đều {done} trong {window} lần gần nhất ở mức này, hơn 3 tuần rồi. Nếu thấy nhẹ, có thể nâng một chút."
  - Button `Nâng mức` opens a dialog "Mức tiếp theo là gì?", placeholder = behavior, note "Nâng một chút thôi. Lúc nào thấy nặng, thu nhỏ lại chỉ một chạm.", then `Lưu` and `Hủy`.

**Vòng thói quen**
- Tín hiệu = "{sau khi|khi} {anchor}, ở {location}". The Dễ thấy text is not spliced in: it is a setup instruction ("Đặt sách lên bàn ăn từ tối hôm trước") and already has its own row under Bốn đòn bẩy.
- Mong muốn = `laws.motive`. Hành động = current level. Phần thưởng = `satisfying.reward`.
- Missing parts show a `Thêm` text button that opens the inline field.

**Bốn đòn bẩy rows** are edited inline with the fields from Flow B. Ticking a task shows the toast "Xong một việc chuẩn bị. Từ giờ bắt đầu sẽ nhẹ hơn."

**Actions**
- **`Đổi việc gắn vào`** opens `/new/anchor` in re-anchor mode: the draft is seeded from the habit, and Tiếp calls `reanchorHabit`.
- **`Đổi lịch`** opens a dialog with the schedule segmented control, then `Lưu` (`changeSchedule`).
- **`Sửa`** goes to `/habit/:id/edit`.
- **`Tạm dừng`** opens a dialog "Tạm dừng đến khi bạn bật lại. Phiếu đã có vẫn giữ nguyên." with `Tạm dừng` and `Hủy`.
  - While paused, the sheet shows "Đang tạm dừng từ {date}." with `Tiếp tục`.
- **`Thôi thói quen này`** opens a dialog "Thói quen này sẽ rời khỏi ngày của bạn. Phiếu đã có vẫn được giữ cho người {statement}." with `Thôi thói quen này` and `Giữ lại`.
  - When dependents are lifted, the toast reads "“{dep}” giờ gắn sau “{newAnchorLabel}”."

**The amber missed-twice block** is repeated at the top of the sheet when it applies.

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
- Title "Thói quen này giúp bạn trở thành ai?", sub "Mỗi lần làm là một phiếu cho người này."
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
- Warning (when `exceedsTwoMinutes`): "Phiên bản này có vẻ dài hơn 2 phút. Thử chỉ bước đầu tiên thôi." with `Thu nhỏ lại` (focuses the input and selects its text) and `Giữ nguyên`.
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

- **Title:** "Bạn đang trở thành".
- **Per active identity**, in `order`:
  - Statement "Tôi là người {statement}" (Câu hỏi 28/38).
  - Tally field (`tallyLayout(votes, width, 'field')`) on the ô-li grid.
  - "Tổng cộng {n} phiếu" (Thân 600).
  - "Nhịp gần đây: {p7} lần trong 7 ngày, {p30} lần trong 30 ngày" (Phụ).
  - Habit sentences as 48px rows linking to `/habit/:id`. Paused habits show the suffix "Đang tạm dừng" and an inline `Tiếp tục`.
  - Secondary button `Thêm thói quen cho người này`, which calls `startDraft({ identity: { existingId } })`.
  - The statement row links to `/identities/:id`.
- **Text button** `Thêm một người` opens an inline prefixed input, then `upsertIdentity`.
- **"Đã cất"** is a collapsed group listing archived identities with their totals.
- **Empty state:** "Bạn chưa viết câu “Tôi là người…” nào." with primary `Viết câu đầu tiên`, which opens the inline input.

### T2a Identity detail (`#/identities/:id`)

- Statement input with the fixed prefix, then `Lưu`.
- Collapsed "Kết quả mong muốn (không bắt buộc)".
- The habit list.
- `Cất đi`: dialog "Cất người này đi? Phiếu đã có vẫn được giữ." with `Cất đi` and `Hủy`.
  - When the identity has active habits, the copy becomes "Còn {n} thói quen cho người này. Hãy chuyển chúng sang người khác hoặc thôi chúng trước." with only `Đã hiểu`.
- Archived identities show `Lấy lại`.

### T3 Cài đặt (`#/settings`)

Groups use Mục headings, rows are at least 48px, and there are no boxes.

1. **Phương pháp**
   - `Về phương pháp` → `/about`.
   - `Sửa ngày bình thường` → `/edit-day`.
2. **Giao diện**
   - "Giao diện": `Theo máy | Sáng | Tối`. Writes `settings.theme` and localStorage `nep:theme` (in try/catch).
   - "Tay cầm máy": `Tay phải | Tay trái`, with the helper "Đổi bên của nút ghi lại trên các dòng thói quen."
   - "Rung khi ghi lại": switch, shown only when `navigator.vibrate` exists or the app is native.
3. **Ngày**
   - "Ngày mới bắt đầu lúc": time input, default 04:00, with the helper "Việc làm sau nửa đêm nhưng trước giờ này vẫn tính cho hôm trước."
4. **Dữ liệu**
   - "Dữ liệu chỉ nằm trên máy này. Dùng sao lưu để chuyển sang máy khác."
   - "Lần sao lưu gần nhất: {chưa có | hôm nay | {n} ngày trước}".
   - `Sao lưu ra tệp`, then the toast "Đã tạo tệp sao lưu." and `lastExportAt` is set.
   - `Khôi phục từ tệp` → `/settings/import`.
   - iOS Safari, non-standalone only: "Dùng Nếp từ màn hình chính" with "Thêm Nếp vào màn hình chính rồi khôi phục từ tệp sao lưu ở đó. Dữ liệu trong Safari không tự chuyển sang." and `Sao lưu ra tệp`.
   - Web only, non-standalone: "Thêm vào màn hình chính" with the platform steps (the iOS steps from O1; on Android "Mở menu trình duyệt, chọn “Cài đặt ứng dụng” hoặc “Thêm vào màn hình chính”.").
5. **Dữ liệu mẫu**
   - `Xem thử với dữ liệu mẫu`, or `Thoát dữ liệu mẫu` when in the demo profile.
6. **Xóa toàn bộ dữ liệu**
   - A dialog: "Xóa toàn bộ dữ liệu trên máy này? Một bản sao được giữ lại trên máy trong trường hợp bạn đổi ý, nhưng hãy sao lưu ra tệp trước nếu cần." with `Xóa toàn bộ` and `Hủy`.
   - It writes a `prewipe` backup, resets to `emptyData`, and goes to `/onboarding`.
7. **Credit line** (Phụ Chì): "Ứng dụng dựa trên các ý tưởng trong sách Atomic Habits của James Clear. Nội dung được viết lại theo cách hiểu riêng, không trích nguyên văn."

### T3a Khôi phục từ tệp (`#/settings/import`)

1. Title "Khôi phục từ tệp", body "Chọn tệp sao lưu .json đã tạo từ Nếp.", button `Chọn tệp` (`<input type="file" accept="application/json,.json">`).
2. The file is checked with `parseBackup` → `migrate` → `validate`:
   - Invalid JSON or shape: "Tệp này không phải bản sao lưu hợp lệ." with `Chọn tệp khác`.
   - A newer schema: "Bản sao lưu này được tạo bởi phiên bản mới hơn. Hãy cập nhật ứng dụng rồi thử lại."
3. The preview shows:
   - "Bản sao lưu ngày {dd/MM/yyyy}: {e} việc trong ngày, {h} thói quen, {c} lần đã làm."
   - When current data exists: "Dữ liệu hiện tại trên máy sẽ được thay thế. Một bản sao của dữ liệu hiện tại được giữ lại trên máy."
   - Primary `Khôi phục`, text button `Hủy`.
4. On confirm:
   - Write a `preimport` backup, then `replaceAll`.
   - Show the toast "Đã khôi phục dữ liệu." and go to `/`. From onboarding, also set `onboardingStep = 'done'`.

### T4 Sửa ngày bình thường (`#/edit-day`, `#/edit-day/rate`)

- `#/edit-day` reuses the O2 component with existing data and the title "Sửa ngày bình thường".
  - It shows the summary line `ratingCounts` sentence (§4 O5) under the title, and a text button `Đánh giá lại` → `/edit-day/rate`.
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

- **Numbers in the `cham` card** are rendered with `formatCompound`, which gives "37,8" and "0,03".
- **Note on the `cham` copy:** "dễ bỏ cuộc" is allowed only inside `about.*`. The guilt phrase on the banned list is "đừng bỏ cuộc".
- **Contextual "Vì sao?" links** open these cards:
  - entry sheet → `nhin`
  - wizard tiny step and habit sheet → `hai-phut`
  - review levers → `don-bay`
  - amber block → `khong-lo-hai-lan`
  - Bản thân → `phieu`
- **Footer** of the list: the credit line from T3.

### Full-screen states

- **Recovery** (`status: 'recovery'`):
  - Title "Không đọc được dữ liệu đã lưu".
  - Body "Dữ liệu gốc vẫn được giữ nguyên trên máy. Bạn có thể tải về để giữ lại, rồi khôi phục từ một bản sao lưu hoặc bắt đầu lại."
  - Buttons: `Tải dữ liệu gốc`, `Khôi phục từ tệp`, and `Bắt đầu lại` (keeps the `corrupt` backup).
- **Read-only** (`status: 'readOnly'`): "Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục." with `Tải lại`.
- **Update available** (toast, never shown while the hash starts with `#/new/` or `#/onboarding`): "Đã có bản cập nhật." with `Tải lại`.
- **ErrorBoundary:** "Đã có lỗi khi hiển thị màn hình này. Dữ liệu của bạn không bị ảnh hưởng." with `Về Ngày` and `Tải dữ liệu gốc`.

---

## 5. Flows

### Flow A: first run

1. **O1.** The user taps `Kể lại một ngày của tôi`. On iOS Safari outside standalone, the add-to-home-screen block is shown first.
2. **O2.**
   - The bookends exist from the start.
   - The user types "6h45 đánh răng" and presses Enter. The row "06:45 Đánh răng" appears and the caret moves to it.
   - The user taps the chip `Pha cà phê`. It is added with bếp, daily.
   - Typing "dậy và tắm" triggers the split prompt, and `Tách` creates "Dậy" and "Tắm".
   - Typing "7h30 ăn sáng" after an entry at 08:15 triggers the out-of-order prompt, and `Chuyển` places it correctly.
   - After at least 3 entries, the user taps `Xong, tôi đã kể hết`.
3. **O3.** The user taps the chip "đọc sách", then `Tiếp`. Alternatively `Để sau`.
4. **O4.**
   - One tap per entry, with auto-advance.
   - For "Chạy xe đi làm", the user taps `Không phải ngày nào cũng có?`, then `Ngày làm việc`.
   - After the last entry, the user taps `Xem tổng kết`.
5. **O5.** The counts sentence appears. The user taps the suggestion "Pha cà phê", which opens the wizard at `behavior` (identity auto-skipped). Alternatively `Xem ngày của tôi`.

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
2. **Backfill block.**
   - It lists `pendingConfirmations(data, today)`: (habit, date) pairs with status `unconfirmed`, newest first. The first 3 are shown, then a text button "Xem thêm {n}".
   - Row copy is "Hôm qua chưa ghi: {currentLevel}" for yesterday, otherwise "{Thứ Ba 20/10} chưa ghi: {currentLevel}".
   - Buttons: `Đã làm` (`logDay done twoMinute`), `Nghỉ có lý do` (`logDay skipped reason 'other'`), `Không làm` (`logDay missed`). Each is one tap and the row disappears.
   - `Để sau` sets `backfillDismissedOn = today`.
   - The word is always "chưa ghi", never "chưa làm".
3. **Check-off.**
   - A tap on the check gives haptic `tap()`, fills the circle (120ms), draws the new tally stroke (220ms), shows the vote line for 3s, and shows the toast.
   - A bundle line flips to "Giờ bạn được: …".
   - A tap on an unscheduled or before-start habit logs a done check-in. The vote line reads "+1 phiếu cho người {statement}" the same way, and rhythm is unaffected.
4. **Undo.** `Hoàn tác` in the toast, or a re-tap on a done check, restores the previous state.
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
- **`Thu nhỏ lại`** (for "thói quen đang hơi khó"): the shrink dialog.
- **`Đổi việc gắn vào`** (for "tín hiệu chưa đủ rõ"): re-anchor mode.
- **`Tạm dừng`:** the pause dialog.
- **Text button `Giữ nguyên, hôm nay tôi làm`:** hides the block for today (`habit.rhythmAckOn = today`, a transient field kept in `progress.rhythmAck[habitId]`). The pending-after-miss shape stays.

### Flow D: breaking a bad habit (v1.1, NOT built in v1, no UI trace in v1)

The schema is reserved (`BreakPlan`, `breakPlans: {}`). This flow is the fixed v1.1 target.

1. **Start.** On a '−' entry sheet, the user taps `Bớt thói quen này`. The flow never starts from a blank form.
2. **Identity.** "Việc này đang đi ngược với ai trong bạn?" (identity radios). Then "Viết một câu cho phiên bản mới của bạn", with a toggle "Tôi là người …" / "Tôi không phải người …" and placeholder "để điện thoại ngoài phòng ngủ".
3. **Cue.**
   - "Điều gì xảy ra ngay trước đó?" is prefilled from the previous entry: "Ngay trước: Chuông báo thức reo, 06:30, ở phòng ngủ".
   - "Lúc đó bạn thường cảm thấy thế nào?" with chips Mệt, Chán, Căng thẳng, Lo, Cô đơn, Bình thường.
   - "Ai thường ở cạnh bạn lúc đó?" (optional).
4. **Need.** "Việc này đang đáp ứng nhu cầu gì?" with chips Giảm căng thẳng, Giải trí, Kết nối, Tránh việc khó, Khác.
5. **Khó thấy hơn.** "Làm sao để không nhìn thấy tín hiệu?" with suggestions "Sạc điện thoại ngoài phòng ngủ" and "Dùng đồng hồ báo thức riêng". Each one becomes a one-time task.
6. **Kém hấp dẫn hơn.** "Không làm việc này, ngay lúc đó bạn được gì?" Then the optional "Câu để nói thành tiếng khi sắp làm", with the template "Mình sắp … Việc này sẽ khiến …".
7. **Khó làm hơn.** "Thêm một bước cản nào?" with suggestions "Đăng xuất app sau mỗi lần dùng" and "Hẹn giờ tắt wifi lúc 23:00". Ticking one shows "Một quyết định làm một lần, có tác dụng lâu dài."
8. **Kém thỏa mãn hơn.** "Ai sẽ cùng bạn giữ cam kết?" with fields "Nếu không giữ được, tôi sẽ …" and a partner name. `Tạo thẻ cam kết`, then `Chia sẻ` (Web Share). Note: "Nếp không tự gửi gì cho ai."
9. **Replacement.** "Muốn có một việc khác đáp ứng cùng nhu cầu, gắn sau “{preceding entry}”?" opens the wizard with that anchor, never the '−' entry.
10. **Review.** "Kế hoạch bớt: {label}" lists the tasks, then `Bắt đầu bớt`.
11. **Avoidance tracking.**
    - The entry row gets `Đã tránh được`. Each tap adds a hollow Chì stroke to a separate pile, with the line "Đã tránh {n} lần".
    - `Hôm nay lỡ làm` answers "Đã ghi. Tín hiệu lúc đó là gì?" Past strokes stay.
    - Two slips in a row: "Hai lần liền rồi. Thử xem đòn bẩy nào đang yếu:" with buttons Khó thấy hơn, Kém hấp dẫn hơn, Khó làm hơn, Kém thỏa mãn hơn.
12. **Day 7.** "Một tuần với kế hoạch này. Việc chuẩn bị nào đã xong? Cách nào giúp nhất? Tín hiệu còn đó không?" with `Điều chỉnh` and `Giữ nguyên`.

---

## 6. Seed / demo data (`domain/seed.ts`)

`makeDemoData(today: DateKey, newId: () => Id): AppData` is deterministic for a given `today`. Demo lives only in `nep:data:demo`, with `progress.onboardingStep = 'done'` and `ratedAt` set.

**Identities:** "đọc sách", "giữ sức khỏe", "viết code cẩn thận".

**Weekday Scorecard** (16 entries including the bookends):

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
| 9 | 11:45 | Gập laptop đi ăn trưa | action | văn phòng | weekdays | = |
| 10 | 12:30 | Lướt mạng xã hội sau bữa trưa | action | văn phòng | weekdays | − |
| 11 | 17:45 | Hết giờ làm | event | văn phòng | weekdays | = |
| 12 | 18:30 | Về đến nhà | action | phòng khách | weekdays | = |
| 13 | 19:00 | Ăn tối | action | bàn ăn | daily | + |
| 14 | 21:00 | Xem YouTube trên sofa | action | phòng khách | daily | − |
| 15 | 22:30 | Lên giường | action | phòng ngủ | daily | + |
| 16 (sleep) | 23:30 | Đi ngủ | action | phòng ngủ | daily | − (rated "đi ngược" with note "Muốn ngủ trước 23:00") |

Totals: 5 +, 4 −, 7 =.

**Habits.** Dates are computed by walking counted days backwards from yesterday, so the states hold on any weekday or weekend.

| Habit | Identity | Anchor | Two-minute / full | Location | Schedule | Start | History | State today |
|---|---|---|---|---|---|---|---|---|
| H1 | đọc sách | entry 4 Pha cà phê | "Mở sách, đọc 1 trang" / "Đọc sách 20 phút" | bàn ăn | daily | today−40 | done on all counted days except: one `skipped` (reason `sick`) at day −12, one confirmed `missed` at day −20 followed by done (1 recovery), three `more` | onTrack, pending today |
| H2 | đọc sách → laws | — | bundle "lướt tin 5 phút", obvious "Đặt sách lên bàn ăn từ tối hôm trước" (task done), satisfying "Gạch chân câu thích nhất", motive "đầu óc thư thả trước giờ làm" | | | | | |
| H3 | viết code cẩn thận | habit H1 (chained) | "Viết 1 dòng vào sổ" / "Ghi lại 1 điều học được hôm qua" | bàn ăn | daily | today−18 | done except a confirmed `missed` on the last counted day (yesterday) | missedOnce |
| H4 | giữ sức khỏe | entry 12 Về đến nhà | "Trải thảm, giãn cơ 1 động tác" / "Giãn cơ 10 phút" | phòng khách | weekdays | today−30 | done mostly. Last 2 counted days confirmed `missed`. Past double miss 3 weeks earlier followed by done | missedTwice |
| H5 | giữ sức khỏe | entry 13 Ăn tối | "Rót cốc nước để sẵn cạnh giường" / "Uống đủ nước buổi tối" | bàn ăn | daily | today−10 | done except the last counted day, which has NO check-in | unconfirmed (backfill row) |

Row H2 is not a separate habit: it lists the Four-Laws data attached to H1.

- H1 has a level history: `[{ from: start, text: 'Mở sách, đọc 1 trang', reason: 'start' }]`. It is upgrade-eligible (≥12 of last 14, ≥21 days on level).
- H4 has an `easy` prep "Để thảm tập dựng sẵn cạnh sofa" with `attachToEntryId` = entry 11, so the prep line shows under "Hết giờ làm".
- The test `seed.test.ts` asserts that the seed validates and that H1..H5 produce exactly the listed states for every weekday of `today`.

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
  breakPlanId?: Id;           // reserved v1.1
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
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  retiredAt?: ISODateTime;
}

// ---------- tracking ----------
export type CheckInKey = `${Id}|${DateKey}`;
export type SkipReason = 'sick' | 'rest' | 'travel' | 'other';

interface CheckInBase { habitId: Id; date: DateKey; loggedAt: ISODateTime; tzOffsetMin: number }
export type CheckIn =
  | (CheckInBase & { status: 'done'; size: 'twoMinute' | 'more' })
  | (CheckInBase & { status: 'skipped'; reason: SkipReason })
  | (CheckInBase & { status: 'missed' });     // user-confirmed "Không làm"
// No check-in on a counted past day:
//   within backfill window -> 'unconfirmed' (derived); older -> implicit miss (derived).

// ---------- break plan (reserved v1.1; always {} in v1) ----------
export interface BreakPlan {
  id: Id; entryId: Id; identityId?: Id;
  statement?: { kind: 'iAm' | 'iAmNot'; text: string };
  cue: { precedingEntryId?: Id; location?: string; timeMin?: Minute; feelings: string[]; people?: string };
  need?: 'stress' | 'entertainment' | 'connection' | 'avoidance' | 'other'; needNote?: string;
  invisible: OneTimeTask[]; difficult: OneTimeTask[];
  unattractive?: { reframe?: string; pointAndCall?: string };
  unsatisfying?: { partner?: string; consequence?: string };
  replacementHabitId?: Id;
  events: { date: DateKey; at: ISODateTime; type: 'avoided' | 'slip'; cueNote?: string }[];
  status: 'active' | 'paused' | 'ended'; reviewOn?: DateKey;
  createdAt: ISODateTime; updatedAt: ISODateTime;
}

// ---------- settings + document ----------
export interface Settings {
  dayStartMin: Minute;                     // default 240
  theme: 'system' | 'light' | 'dark';      // default 'system'
  haptics: boolean;                        // default true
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
  backupReminderDismissedOn?: DateKey;
  rhythmAck: Record<Id, DateKey>;          // "Giữ nguyên, hôm nay tôi làm"
}

export const SCHEMA_VERSION = 1 as const;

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
  upgrade: { eligible: boolean; done: number; window: number; daysOnLevel: number };
}

export type AnchorIssue =
  | { code: 'frequencyGap'; days: Weekday[] }
  | { code: 'anchorPaused' }
  | { code: 'locationDiffers'; anchorLocation: string };

export type TimelineItem =
  | { kind: 'entry'; entry: ScorecardEntry; scheduledToday: boolean; prepLines: { habitId: Id; text: string }[]; gapBeforePx: number }
  | { kind: 'habit'; habit: Habit; anchorLabel: string; anchorKind: 'action' | 'event' | 'habit'; chained: boolean;
      timeMin?: Minute; stats: HabitStats; isNew: boolean; bundle?: { text: string; unlocked: boolean }; issues: AnchorIssue[] }
  | { kind: 'now'; nowMin: Minute }
  | { kind: 'gap'; minutes: number }
  | { kind: 'collapsed'; entryIds: Id[] }
  | { kind: 'sleep'; minutes: number }
  | { kind: 'orphans'; habits: Habit[] };
```

**Storage keys** (prefix `config.STORAGE_PREFIX = 'nep:'`):

| Key | Content |
|---|---|
| `nep:profile` | `'real' \| 'demo'` |
| `nep:data:real`, `nep:data:demo` | `AppData` JSON string |
| `nep:draft` | `HabitDraft` JSON |
| `nep:backup:<premigrate\|preimport\|prewipe\|corrupt>:<iso>` | Raw snapshots, newest 3 kept per reason |
| localStorage `nep:theme` | First-paint theme, read in `index.html` inside try/catch |

**Schema version and migrations**
- `SCHEMA_VERSION = 1`. `migrations.ts` exports `MIGRATIONS: readonly Migration[] = []` and `migrate(raw)`, as in the architecture.
- A shipped migration is never edited.
- Every non-additive change bumps the version and adds `__fixtures__/v{N}.sample.json`.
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
- `splitCompound(label): [string, string] | null` splits on the first " và ", " rồi " or ",". A decimal comma (a digit on both sides: "1,5 lít", "7,5km") and any separator inside parentheses ("Ăn sáng (bánh mì, sữa)") do not count. Both parts must be at least 2 characters, and the second part is capitalized.
- `lowerFirst(s)` lowercases the first letter unless the text starts with a name: a first word with another capital ("YouTube", "TV") or a name from the small `LEADING_NAMES` list typed with its capital ("Netflix", "Facebook", "Zalo", "Google", "Hà Nội"). `copy/sentences.ts` keeps an identical copy.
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
// chronological walk startDate..today over days with status in {done, missed, implicitMiss}
// (today only if done); count each 'done' whose previous such day is missed or implicitMiss.

totalReps(habitId, checkIns): number      // all done check-ins, any day (bonus days included)

canAnchor(h, checkIns, today, {window, minDone}, backfillDays)
// last `window` days with status in {done, missed, implicitMiss} (up to yesterday, plus today if done);
// ok = done >= minDone && lifecycle === 'active'; considered = how many such days there were (< window
// while the habit is young)

upgradeEligibility(h, checkIns, today, {window, minDone, minDaysOnLevel}, backfillDays)
// level = currentLevel(h, today); daysOnLevel = diffDays(today, level.from)
// considered days = as in canAnchor, restricted to days >= level.from
// eligible = daysOnLevel >= minDaysOnLevel && considered.length >= window && done >= minDone && lifecycle === 'active'

calendarCells(h, checkIns, today, backfillDays, weeks = 5): { date; status: DayStatus; size?: 'twoMinute' | 'more'; isToday: boolean; loggable: boolean }[]
// Monday-first grid ending with the week containing today

pendingConfirmations(data, today): { habitId; date }[]
// every active, non-paused habit; dates in [today-backfillDays, yesterday] with status 'unconfirmed'; newest first

habitStats(data, h, today): HabitStats      // composes the above
```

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
- strip and block: `aria-label="{totalReps} phiếu cho người {statement}, {windowCount} trong 4 tuần gần đây"`;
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
- **Unavailable:** habits failing `canAnchor` (with reason `notConsistent`) and the sleep bookend (`sleep`).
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
// entries only; excludes sleep, rating '−', vague; requires daily, falling back to weekdays when fewer than n;
// same score without location/pair terms

wouldCycle(data, habitId, anchor): boolean          // walk anchor chain upward; true if habitId is reached
stackTail(data, ref: AnchorRef): Habit | undefined  // last habit in depth-first order of the chain under ref
stackChain(data, habitId): [ScorecardEntry, ...Habit[]]
suggestReanchor(data, entryId): AnchorRef           // previous active entry in order (the wake entry if none)
issuesFor(data, h, today): AnchorIssue[]            // frequencyGap / anchorPaused / locationDiffers
```

**Structural invariant.** A habit's position is derived only from `anchor` and `stackOrder`. Commands guarantee:
- `moveEntry` and `updateEntry` carry the stack along automatically, since position is derived.
- `archiveEntry` with dependents requires `reanchorTo`. Dependents are appended after the target's existing children, keeping their relative `stackOrder`.
- `archiveEntry` also moves every prep line attached to the entry (`laws.easy.attachToEntryId` of non-retired habits): to `reanchorTo` when it is an entry, else to `suggestReanchor`, whichever first is still earlier in the day than the habit's root entry. With neither, the prep becomes a one-time task. No habit is left pointing at an archived entry.
- `retireHabit` lifts its direct children to its own anchor, after its siblings.
- `reanchorHabit` rejects cycles (`ANCHOR_CYCLE`) and ineligible habit anchors (`ANCHOR_NOT_ELIGIBLE`).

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
| `updateEntry` | `{ id; patch }` | |
| `moveEntry` | `{ id; dir }` | No-op for bookends. Never moves across the bookends |
| `rateEntry` | `{ id; rating; note? }` | |
| `archiveEntry` | `{ id; reanchorTo? }` | Moves attached prep lines (§8.7) |
| `finishListing`, `finishRating` | `{}` | |
| `setOnboardingStep` | `{ step }` | |
| `upsertIdentity` | `{ id?; statement; desiredOutcome? }` | |
| `archiveIdentity`, `restoreIdentity` | `{ id }` | Archive throws `INVALID_INPUT` while active habits exist |
| `createHabitFromDraft` | `{ draft }` | |
| `updateHabit` | `{ id; patch }` | An unknown new `attachToEntryId` is `INVALID_INPUT`. An archived one (laws read before the delete) keeps the stored live prep entry, else the prep becomes a one-time task |
| `editCurrentLevel` | `{ id; text }` | |
| `logDay` | `{ habitId; date; status; size?; reason? }` | Throws `DATE_NOT_LOGGABLE` outside `isLoggable` |
| `clearDay` | `{ habitId; date }` | |
| `setSize` | `{ habitId; date; size }` | |
| `shrinkHabit`, `levelUpHabit` | `{ id; text }` | Appends a `HabitLevel` from today. Same-day repeat replaces the last level |
| `changeSchedule` | `{ id; schedule }` | Appends `Dated` from today, replacing a same-day entry |
| `reanchorHabit` | `{ id; anchor }` | |
| `pauseHabit`, `resumeHabit`, `retireHabit` | `{ id }` | |
| `addTask`, `completeTask`, `uncompleteTask` | | |
| `ackRhythm` | `{ habitId }` | |
| `dismissBackfill`, `dismissBackupReminder` | `{}` | |
| `markExported` | `{}` | |
| `updateSettings` | `Partial<Settings>` | |

### 8.12 Unit tests to write (Vitest, `domain` project, both TZ runs)

| File | Tests |
|---|---|
| `time.test.ts` | `toDateKey` at 06:59 in UTC+7 does not return yesterday; `logicalToday` at 00:40, 03:59 and 04:00 with dayStart 240; `addDays` across 2026-03-08, 2026-11-01, month and year ends, and 2028-02-29; `isLoggable` at the window edges (0, 7, 8); `startDateFor` before, at and after the anchor end, and across midnight |
| `schedule.test.ts` | `covers` gap lists; `intersectSchedules` normalisation; `scheduleOn` and `currentLevel` with mid-history changes; pause boundaries (`to` exclusive) |
| `text.test.ts` | every detector with diacritics, folded and NFD input; `parseTimedLine` on "6h45 đánh răng", "đánh răng 6:45", "18g ăn tối", "7 giờ 15 họp", "đọc sách 20 phút" (no time), "25h chạy" (invalid kept); `splitCompound`; `suggestTwoMinute` table and fallback |
| `scorecard.test.ts` | midpoint insert; rebalance; inserts never pass the sleep bookend; 00:30 placed after 23:00 with dayStart 04:00; `outOfOrder`; `ratingCounts`; `gapPx(0)=0`, `gapPx(25)=20`, `gapPx(200)=40` |
| `rhythm.test.ts` | onTrack; done today repairs; yesterday unlogged gives `unconfirmed` (pending = [yesterday]); confirmed missed gives `missedOnce`; two confirmed gives `missedTwice`; one confirmed plus one unconfirmed gives `unconfirmed`; unlogged older than 7 days gives implicit `missedTwice`; skipped days transparent; pause transparent; before start; weekday habit on Monday with Thu+Fri missed gives `missedTwice`; a schedule change judged per day; bonus rep on an unscheduled day counts in `totalReps` but not `recent`; `recoveries` counts done-after-miss and is unaffected by unconfirmed; `canAnchor` 10/14; `upgradeEligibility` false at 12/14 with 20 days on level, true at 21, and reset by `shrinkHabit` |
| `votes.test.ts` | `votes` never decreases when a miss is added; retired habits and archived identities keep votes; `pace` window edges; `tallyLayout` for strip at width 218 (9 groups, capacity 45) and field hidden counts; `strokeJitter` determinism and range |
| `anchors.test.ts` | scoring and order; frequency override bucket; vague penalty; unavailable habit reasons; sleep excluded; `wouldCycle`; `stackTail` depth-first; `suggestReanchor`; `effectiveTime` chain and an unknown time propagating undefined; `rankFirstHabitAnchors` |
| `timeline.test.ts` | a two-deep chain stays contiguous after the anchor; siblings by stackOrder; moving the anchor entry moves the whole chain; prep line placement; gap item over 120 minutes; now marker only when bracketed; interpolation never sets a displayed time; collapsed run rules (not adjacent to a habit or now); sleep band minutes; orphan after a corrupted import; retired habits hidden while their check-ins survive in votes; `nextUp` |
| `commands.test.ts` | `archiveEntry` throws with dependents and re-anchors with `reanchorTo`; `retireHabit` lifts children; `reanchorHabit` cycle; `logDay` window; shrink and level-up append; `createHabitFromDraft` creates identity, tasks, startDate and stackOrder |
| `draft.test.ts` | `visibleSteps` auto-skip; missing keys per step; warning priority and `dismissed`; `canCommit` |
| `accumulation.test.ts` | `compound(0.01,365)` ≈ 37.78 (±0.01); `compound(-0.01,365)` ≈ 0.0255; `formatCompound` gives "37,8" and "0,03" |
| `validation.test.ts` / `migrations.test.ts` | malformed, newer version, missing optional fields defaulted; every fixture migrates and validates |
| `seed.test.ts` | the seed validates; H1–H5 states hold for each of 7 consecutive `today` values |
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
  --radius-md: 12px;   /* buttons, jump pill */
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

**Motion**
- **Responses only:**
  - press: scale .96, `--dur-press`;
  - check fill: `--dur-fill`;
  - stroke draw: `--dur-stroke`;
  - row expand: `--dur-expand`;
  - sheet: translateY `--dur-sheet`;
  - toast: fade `--dur-fill`;
  - rating auto-advance: 200ms.
- **The one orchestrated moment** plays after `Bắt đầu`:
  1. Scroll the anchor to 35% height (`--dur-open`).
  2. Rows below translate open by the new row's height (`--dur-open`).
  3. The branch path draws (180ms).
  4. The new row fades in with "mới" (160ms).

  The total is capped at `--dur-orchestrated-max` (800ms). Input is never blocked. Any pointerdown, keydown or wheel finishes it instantly.
- **`prefers-reduced-motion: reduce`:** every transform and draw becomes a 100ms opacity fade or nothing, and scrolling is instant.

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
- Runtime: react, react-dom 19.3.0; wouter 3.13.0; zustand 5.0.15; idb-keyval 6.3.0; @fontsource/be-vietnam-pro 5.3.0.
- Dev: as listed in the architecture.
- Install with `npm install --before=2026-10-08` and `save-exact`.

**Scripts and config:** as in the architecture (§1 and §9), with these changes:
- `manifest.name/short_name = 'Nếp'` and `lang: 'vi'`.
- Theme colors as in §9.
- The CSP plugin is production-only.
- The vitest projects are `domain` and `ui`.

**Routing mode:** wouter `useHashLocation`, `base: './'`.

**File plan**

```
index.html                         lang="vi", viewport-fit=cover, interactive-widget=resizes-content, theme-color, no-flash theme script
vite.config.ts                     base './', react, VitePWA (prompt, manual register), CSP build plugin, vitest projects
.npmrc                             save-exact=true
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
src/domain/time.ts                 DateKey/Minute helpers, logical day, isLoggable, startDateFor
src/domain/schedule.ts             schedule sets, covers, intersect, effective-dated lookups, isScheduled
src/domain/text.ts                 Vietnamese normalisation, detectors, parseTimedLine, splitCompound, suggestions
src/domain/scorecard.ts            ordering, insertAfter, placeByTime, outOfOrder, beforeWake, inversions, counts, gapPx
src/domain/anchors.ts              candidates, ranking, first-habit ranking, cycle, chain, tail, reanchor, issues
src/domain/timeline.ts             buildTimeline, nextUp
src/domain/rhythm.ts               dayStatus, todayState, rhythm, recent, recoveries, canAnchor, upgrade, calendar, pending
src/domain/votes.ts                votes, pace, voteStrokes, tallyLayout, strokeJitter, identitySummaries
src/domain/accumulation.ts         compound
src/domain/commands.ts             all commands in §8.11
src/domain/draft.ts                visibleSteps, validateStep, canCommit, draftToHabit, oneAtATimeNudge
src/domain/validation.ts           AppData/BackupFile guards + defaults
src/domain/migrations.ts           MIGRATIONS, migrate
src/domain/seed.ts                 makeDemoData
src/domain/empty.ts                emptyData(ctx)
src/domain/__fixtures__/v1.sample.json   fixture for migration tests
src/domain/*.test.ts               tests in §8.12, plus purity.test.ts

src/copy/vi.ts                     every UI string (as const + interpolation fns), grouped by screen; about.* cards
src/copy/sentences.ts              planSentence, placePhrase, identityLine, voteLine, lowerFirst, reasonLine
src/copy/format.ts                 formatMin, parseHHmm, formatDateVi, formatDuration, formatCompound, scheduleLabel, relativeDays
src/copy/copy.test.ts              banned-phrase, spelling, metaphor, emptiness lint

src/store/appStore.ts              zustand: status, profile, data, saveState, storageKind, undo, apply, revertUndo, switchProfile, replaceAll
src/store/persistence.ts           hydrate, debounced save, flush, retry, cross-tab, backups, export/import helpers
src/store/selectors.ts             useTimeline, useHabitStats, useIdentitySummaries, useAnchorCandidates, usePendingConfirmations
src/store/draftStore.ts            HabitDraft state persisted under nep:draft; startDraft, patchDraft, clearDraft
src/store/uiStore.ts               transient UI: expandedRuns, toast queue, insertion animation target
src/store/*.test.ts                hydrate/save/flush/profile/undo/import round-trip

src/platform/env.ts                isNative, isIOS, isStandalone
src/platform/kv.ts                 KVStore + openKV (idb → localStorage → memory)
src/platform/clock.ts              useClock (30s aligned tick, visibility, resume), makeCtx
src/platform/ids.ts                newId with getRandomValues fallback
src/platform/haptics.ts            tap(): navigator.vibrate?.(10) when settings.haptics
src/platform/files.ts              exportJson (Web Share files → <a download>), pickJsonFile
src/platform/sw.ts                 registerSW + update toast gating
src/platform/lifecycle.ts          onHide(flush), onResume(refresh)
src/platform/persist.ts            requestPersist() once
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
src/ui/ChipRow.tsx                 single horizontally scrolling chip row
src/ui/Sheet.tsx                   <dialog> bottom sheet tied to a route
src/ui/Dialog.tsx                  centered <dialog> for confirms (no window.confirm)
src/ui/Toast.tsx                   role=status toast with up to 2 actions
src/ui/StepHeader.tsx              back, progress bar with accurate aria-label, close
src/ui/PinnedFooter.tsx            sticky footer above keyboard/safe area
src/ui/EmptyState.tsx              text + action
src/ui/Banner.tsx                  persistent warning banner (storage, demo)
src/ui/Tally.tsx(+.module.css)     SVG tally on ô-li grid, sizes strip/block/field
src/ui/CheckControl.tsx            28px shape per state in 48px hit area, aria-pressed
src/ui/ErrorBoundary.tsx           fallback with "Tải dữ liệu gốc"
src/ui/VisuallyHidden.tsx          sr-only text
src/ui/Icon.tsx                    inline SVG icons (tab bar, chevron, close)

src/app/App.tsx                    Router(hash), status gates (recovery/readOnly), route table, guards
src/app/AppShell.tsx               phone column, safe areas, tab bar visibility
src/app/TabBar.tsx                 Ngày / Bản thân / Cài đặt
src/app/routes.ts                  path constants, typed navigate, closeSheet()
src/app/StatusScreens.tsx          Recovery and ReadOnly screens

src/features/onboarding/Welcome.tsx      O1 incl. iOS block
src/features/onboarding/ListPass.tsx     O2 (also used by /edit-day)
src/features/onboarding/IdentityStep.tsx O3
src/features/onboarding/RatePass.tsx     O4 (also used by /edit-day/rate)
src/features/onboarding/Summary.tsx      O5 with first-habit suggestions
src/features/onboarding/chips.ts         memory-jogger chip data and day-part selection
src/features/today/TodayScreen.tsx       T1 container, blocks, scroll-on-open, sheets outlet
src/features/today/Timeline.tsx          renders TimelineItem[] as <ol>
src/features/today/EntryRow.tsx          entry row
src/features/today/HabitRow.tsx          habit row with height budget, vote line swap, amber block
src/features/today/NowMarker.tsx         now line
src/features/today/GapRow.tsx            compressed gap, collapsed run, sleep band
src/features/today/BackfillBlock.tsx     pending confirmations rows
src/features/today/JumpPill.tsx          next-up pill
src/features/today/insertion.ts          orchestrated insertion controller (cap, interrupt, reduced motion)
src/features/scorecard/EntrySheet.tsx    T1a
src/features/scorecard/ReanchorDialog.tsx delete-with-dependents dialog
src/features/scorecard/EditDay.tsx       T4 wrapper around ListPass/RatePass
src/features/wizard/WizardLayout.tsx     frame, live sentence, step routing
src/features/wizard/StepIdentity.tsx
src/features/wizard/StepBehavior.tsx
src/features/wizard/StepTiny.tsx
src/features/wizard/StepAnchor.tsx       picker, collapsed prefill, warnings
src/features/wizard/StepReview.tsx       summary, levers disclosure, start
src/features/wizard/LeversFields.tsx     four laws + motive fields (also used in edit)
src/features/habit/HabitSheet.tsx        T1b
src/features/habit/DotCalendar.tsx       5-week grid with loggable cells
src/features/habit/LoopChain.tsx         Vòng thói quen
src/features/habit/LeversChecklist.tsx   Bốn đòn bẩy rows
src/features/habit/LevelSection.tsx      Mức, shrink/upgrade dialogs
src/features/habit/HabitEdit.tsx         T1c
src/features/identities/IdentitiesScreen.tsx  T2
src/features/identities/IdentityDetail.tsx    T2a
src/features/settings/SettingsScreen.tsx      T3
src/features/settings/ImportFlow.tsx          T3a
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
- **Spelling style:** `/(o[áàảãạ]|o[éèẻẽẹ]|u[ýỳỷỹỵ])(?!\p{L})/u` is banned, enforcing "Thỏa", "Xóa", "khỏe", "Hủy".
- No string contains " · " or " — ".
- No word of 3+ letters is fully uppercase.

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
- [ ] O2 shows the bookends "Thức dậy 06:30" and "Đi ngủ 23:00". "6h45 đánh răng" + Enter adds "06:45 Đánh răng" and keeps the keyboard and focus. "đọc sách 20 phút" gets no time.
- [ ] The chip row is one horizontal line. Used chips disappear.
- [ ] "dậy và tắm" offers the split. A time earlier than an entry above shows the "Chuyển lên đúng chỗ?" prompt.
- [ ] Reloading mid-O2 resumes O2 with every entry.
- [ ] The first-run order is list, then identity, then rate. The progress label reads "Bước n trên 3".
- [ ] O4 rating buttons stay in place for every entry, auto-advance, and "Quay lại" re-rates the previous entry. Skipping the identity shows "Về lâu dài, việc này có giúp bạn không?".
- [ ] O5 shows the counts sentence and 3 ranked anchors with reasons. Tapping one opens the wizard with the anchor prefilled.

Home
- [ ] The home header shows the date and the identity line. There is no "+ − =" tally on home.
- [ ] Rating glyphs on home are Chì for all three values.

Wizard
- [ ] From the home entry row to the saved habit takes ≤7 taps with one identity and an anchor that has a location. The identity step is skipped and the progress reads "Bước 1 trên 4".
- [ ] The wizard cannot be swiped away. Browser back goes one step back. "Đóng" keeps the draft, and home shows "Bạn đang thêm dở".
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
- [ ] The tally strip never exceeds one line, even with demo data. The count beside it equals `totalReps`.
- [ ] The ô-li grid appears only behind tallies, in both themes.
- [ ] A row shows at most label + 3 lines, except the amber block.
- [ ] The jump pill sits in the bottom thumb zone and scrolls to the next pending habit.
- [ ] A run of 4 or more far-off entries collapses to "{n} việc khác".
- [ ] The now line appears only when bracketed by known times. Interpolated times are never shown.
- [ ] Gaps over 2h show "{n} tiếng". The sleep band reads "Ngủ, khoảng …".

Rhythm (verified with demo data)
- [ ] H5 shows the backfill row "Hôm qua chưa ghi: …" with 3 one-tap answers. "chưa làm" never appears for unconfirmed days.
- [ ] H3 shows "Hôm qua lỡ một lần, chuyện bình thường. …". H4 shows the amber block with cause wording, "Thu nhỏ lại", "Đổi việc gắn vào", "Tạm dừng" and "Giữ nguyên, hôm nay tôi làm".
- [ ] Marking a demo habit's two latest days unlogged turns the amber block into confirmation rows. No shrink suggestion appears until both days are answered "Không làm".
- [ ] Each check state differs by shape: pending, pending-after-miss, done, skipped, unscheduled, paused, before start.

Habit sheet and Bản thân
- [ ] The habit sheet shows "Tổng cộng n phiếu", "Nhịp gần đây: …" and "Đã quay lại ngay sau khi lỡ: …". There is no "lần gần nhất lỡ hai lần" metric anywhere.
- [ ] The calendar distinguishes done, more, missed, unconfirmed and skipped by shape. Cells within 7 days are editable.
- [ ] "Thu nhỏ lại" is always visible. On demo H1, "Nâng mức" appears. A newly shrunk level hides it until 21 days pass.
- [ ] Bản thân shows the cumulative total as the headline and the rolling counts labelled "Nhịp gần đây".

Entry delete and re-anchor
- [ ] Deleting an entry that carries habits opens the re-anchor dialog. After the move, the habits sit after the chosen entry. Moving an anchor up or down moves its stack along.

Settings, import and storage
- [ ] "Sao lưu ra tệp" downloads or shares `nep-sao-luu-YYYY-MM-DD.json`.
- [ ] Import of a bad file shows "Tệp này không phải bản sao lưu hợp lệ.". A valid file shows the preview counts and replaces the data on confirm, and a `preimport` backup exists.
- [ ] Blocking IndexedDB and localStorage (private mode simulation) shows the persistent memory banner. A forced write failure shows the save-error banner and the check-off stays visible.

Copy, accessibility and PWA
- [ ] No UI string contains: chuỗi, streak, %, xuất bản, Hợp nhất, hạt, dòng ngày, "Thoả". `npm run test:run` passes the copy lint.
- [ ] Every target is ≥44px. Focus rings are visible, and violet-filled buttons show the double ring. axe passes with no violations on every screen in light and dark.
- [ ] Only Be Vietnam Pro latin + vietnamese woff2 files load. Text such as "Ặ Ỗ ữ ệ" renders without clipping at every role.
- [ ] After the first load, an offline reload works. The manifest is present. The update toast never appears inside the wizard or onboarding.
- [ ] Desktop width shows a centered 430px column with no horizontal scroll at 320px either.

---

## 12. Out of scope for v1

- **Bad-habit tools:** the break-bad flow (Flow D), avoidance tally, pointing-and-calling, habit contract and share card. The schema is reserved and the concept lives only in the "Bớt một thói quen" About card.
- **Diagnostics:** the "Đâu là chỗ khó?" multi-step diagnosis. v1 has the inline cause-mapped amber block only.
- **Reflection:** weekly review, Scorecard re-run diff and snapshots, values check-in, plateau card in context.
- **Refinements:** Goldilocks feel rating, decisive-moment stars, "Thử nghiệm" tag, social-norm field, weekend or second-day templates, per-place view.
- **Interactions:** drag-and-drop reordering, long-press actions of any kind, placing mode with draggable slots.
- **Platform:** reminders and notifications of any kind, widgets, lock-screen check-off; the Capacitor wrap and native adapters (phase 2; packages listed in the architecture are not installed).
- **Data:** sync, accounts, backend, multi-device merge, import merge (import replaces only); analytics, telemetry, network requests of any kind.
- **Charts:** charts, growth projections or any use of compounding math on user data.