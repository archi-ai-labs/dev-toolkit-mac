# Technical architecture v1 (superseded where docs/SPEC.md §0 says so)

### 0. Decisions at a glance

| Concern | Decision | Reason |
|---|---|---|
| Framework | React 19.3 + TypeScript 6.0 + Vite 8, keep the existing scaffold | It is already in the repo, and TS 6 `erasableSyntaxOnly` keeps the code plain JS-compatible |
| Router | `wouter` 3.13 with `useHashLocation` | About 2 KB. Hash URLs work on any static host, under Capacitor and from a file path, with no rewrite config |
| State | `zustand` 5 holds one `AppData` document; every mutation is a pure command in `src/domain` | Selector subscriptions are tiny, and the logic stays testable without React |
| Dates | No date library. About 120 lines of civil-date helpers in `domain/time.ts` | We only need date keys, weekday and add/diff days. UTC arithmetic on civil dates avoids DST bugs |
| IDs | `crypto.randomUUID()` with a `crypto.getRandomValues` fallback, zero dependencies | `randomUUID` is missing on insecure origins such as a phone hitting `http://192.168.x.x:5173` |
| Persistence | IndexedDB through `idb-keyval`, one versioned JSON document, with localStorage and then memory as fallbacks | Async, large quota, fits the data size (well under 1 MB per year). One document makes migrations and backups trivial |
| Validation | Hand-written guards in `domain/validation.ts` | Keeps dependencies few, and the schema is small |
| Styling | CSS custom-property tokens plus CSS Modules (built into Vite) | Gives a distinctive look with no UI kit |
| Dialogs | Native `<dialog>` with `showModal()` | Focus trap and Esc come for free. Works on iOS 15.4+ and Android WebView |
| PWA | `vite-plugin-pwa` 2.0 (generateSW, `registerType: 'prompt'`, manual registration only when not native) | Precaches hashed assets correctly. The prompt avoids reloading in the middle of the wizard |
| Fonts | `@fontsource/be-vietnam-pro` (UI/body) and `@fontsource-variable/fraunces` (display), latin and vietnamese subsets only | Self-hosted and offline. Be Vietnam Pro was drawn for Vietnamese diacritics |
| Tests | Vitest 5 with two projects (domain on `node`, UI on `jsdom`), Testing Library, `fake-indexeddb`, `axe-core`. Optional Playwright e2e | Domain tests run fast. jsdom only where the DOM is needed |
| Lint | oxlint (already present) with the `jsx-a11y` plugin enabled | No ESLint stack |

Support floor: iOS/iPadOS 16+ (Safari and WKWebView) and Android WebView/Chrome 107+. That matches Vite 8's default `baseline-widely-available` target, so no `build.target` override is needed.

---

## 1. Dependencies and version policy

**Policy**
- Pin exact versions (`.npmrc`: `save-exact=true`) and commit `package-lock.json`. Set up and reinstall with `npm ci`, which installs exactly what the lockfile names.
- Cooling-off rule: a version is adopted only after it has been public for 14 days or more. `.npmrc` enforces it with `min-release-age=14`, so `npm install` and `npm update` never resolve anything younger. It replaces the old `npm install --before=<date>`; npm refuses `--before` while `min-release-age` is set.
- Security exception: a vetted security fix may skip the wait for that one command, `npm install <pkg>@<fixed> --min-release-age=0`, and the commit message names the package and the advisory. The dev server is the one tool that listens on a socket, so a Vite security release qualifies. Never pin vite below 8.3.3: 8.3.0 to 8.3.2 carry the six dev-server advisories of Oct 2026 (GHSA-9jrq-w75r-8gcw, GHSA-rq7h-c2jc-7f22, GHSA-698v-4r3x-3vcv, GHSA-r825-w8mm-5pxw, GHSA-587h-7wmj-h5pm, GHSA-vfpm-58rq-9qcg).
- `ignore-scripts=true`: no dependency's `preinstall`, `install` or `postinstall` runs, which is where the 2025 npm worms ran. `npm run <name>` still runs its own script but skips `pre<name>`/`post<name>` hooks, so scripts chain with `&&`. Today only fsevents (dev, optional, macOS) declares an install script, and it ships a prebuilt binary. A later dependency that needs one, such as a Capacitor plugin, is reviewed with `npm view <pkg> scripts` and then run once with `npm rebuild <pkg> --ignore-scripts=false`.
- `allow-git=none`: no dependency may come from a git URL. Every `resolved` in the lockfile is on `https://registry.npmjs.org/` with a `sha512-` integrity.
- `devEngines` in `package.json`: Node `^24.0.0 || >=26.0.0` and npm `>=11.11.0`, both `onFail: "error"`.
  - The npm entry is the one that guards installs. npm 10.9 and later read `devEngines`, so npm 10.9 to 11.10 stop with `EBADDEVENGINES` before `install`, `ci`, `update` or `run`.
  - npm older than 10.9 ignores `devEngines`, `min-release-age` and `allow-git` without a warning. The cooling-off and no-git rules therefore hold only when npm 11.11 or later runs the command: check `npm -v` before installing.
  - The Node range sets no patch floor, so the dev server (`.claude/launch.json` starts it with `npm run dev`), the preview and every script start on any Node 24 release. No locked package needs more: vitest asks for `^22.12.0 || ^24.0.0 || >=26.0.0`. Use Node 24.22.2, which carries the Node 24 security releases up to 24.22.1 (24.17.0, 24.18.1, 24.22.1); that is a recommendation, not a floor in `devEngines`.
- Ranges still to pin: `package.json` keeps `^`/`~` ranges on react, react-dom and most devDependencies. The lockfile pins every tarball by sha512, so a range only floats on `npm update` or a lockfile regeneration, and `min-release-age` bounds that. vite 8.3.5 and the rolldown 1.2.15 it builds with turn 14 days old on 2026-11-04. From 2026-11-05, replace each range with the locked version in the tables below. Before that, exact pins fail under the gate (`ERESOLVE` on vite 8.3.5), and a lockfile regenerated from scratch resolves older patches than the locked ones (vite 8.3.4, still above 8.3.3).
- Audit with plain `npm audit`, never `--omit=dev` alone. The generated `sw.js` bundles workbox-core, workbox-precaching, workbox-routing and workbox-strategies, which stay dev packages through workbox-build, so an advisory on any `workbox-*` package counts as a runtime one. `sw.js` also carries the AMD loader of `@trickfilm400/rollup-plugin-off-main-thread`, a one-maintainer prerelease fork that workbox-build 7.4 depends on; review its diff whenever workbox-build changes.
- Tooling vs runtime: shipped JS = react, react-dom, wouter, zustand, idb-keyval, workbox-window (pulled in through the PWA register module, so it sits in `dependencies`), the workbox runtime inside `sw.js`, and the font CSS. Everything else is dev-only.
- Capacitor packages are not installed in v1. They are listed here so phase 2 has fixed targets.

**Runtime `dependencies`** (the versions in `package-lock.json`)

| Package | Pin |
|---|---|
| react / react-dom | 19.3.1 |
| wouter | 3.13.0 |
| zustand | 5.0.15 |
| idb-keyval | 6.3.0 |
| workbox-window | 7.4.1 |
| @fontsource/be-vietnam-pro | 5.3.0 |
| @fontsource-variable/fraunces | 5.3.0 |

**`devDependencies`**

| Package | Pin | Note |
|---|---|---|
| vite | 8.3.5 | Never below 8.3.3 |
| @vitejs/plugin-react | 6.1.2 | Oxc transform. React Compiler stays off |
| typescript | 6.0.3 | Keep 6.x. TS 7 (native) is a separate migration |
| @types/react / @types/react-dom | 19.3.0 | |
| @types/node | 24.19.2 | |
| vite-plugin-pwa | 2.0.0 | peer `vite ^8` is supported |
| vitest / @vitest/coverage-v8 | 5.0.5 | Must match each other |
| jsdom | 29.1.1 | Already in the scaffold. `build/csp.test.ts` also parses HTML with it |
| @testing-library/react | 16.3.3 | |
| @testing-library/user-event | 14.6.8 | |
| @testing-library/jest-dom | 7.0.1 | Use the `@testing-library/jest-dom/vitest` entry |
| fake-indexeddb | 6.2.5 | |
| axe-core | 4.14.0 | Called directly; no wrapper package |
| oxlint | 1.89.0 | |
| @playwright/test | 1.64.0 | Optional e2e |
| @axe-core/playwright | 4.13.0 | Optional e2e |
| @vite-pwa/assets-generator | 2.0.0 | One-off icon generation; PNGs are committed |

**Phase 2 (Capacitor), not installed now:** `@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`, `@capacitor/android` at 8.5.3; `@capacitor/app` 8.1.2; `@capacitor/haptics` 8.0.2; `@capacitor/share` 8.0.3; `@capacitor/filesystem` 8.1.4; `@capacitor/status-bar` 8.0.4. `min-release-age` re-checks the 14-day rule on the day of install. Run `npm view <pkg> scripts` on each one first, because `ignore-scripts` skips any install script it declares.

**Scripts**
```json
{
  "dev": "vite",
  "dev:lan": "vite --host",
  "build": "tsc -b && vite build",
  "preview": "vite preview",
  "preview:lan": "vite preview --host",
  "lint": "oxlint",
  "typecheck": "tsc -b",
  "test": "vitest",
  "test:run": "TZ=Asia/Ho_Chi_Minh vitest run",
  "test:tz": "TZ=America/New_York vitest run --project domain",
  "coverage": "vitest run --coverage",
  "check": "npm run lint && npm run typecheck && npm run test:run && npm run test:tz",
  "e2e": "playwright test",
  "icons": "pwa-assets-generator --preset minimal-2023 public/icon.svg"
}
```
`dev` and `preview` listen on localhost only: `vite.config.ts` sets no `server.host`, and `preview.host` falls back to it. The `:lan` variants bind every interface for the phone on a trusted Wi-Fi. They serve plain HTTP, so a peer on that network can read and alter what the phone loads, and under `dev:lan` it can also read the project source the dev server serves; use the sample data there (README).

`build/devGuards.ts` guards the dev server's `/__open-in-editor`, which opens any absolute path in the developer's editor. It answers 403 unless both rules pass:
- The request comes from a loopback address (`127.0.0.1`, `::1` or `::ffff:127.0.0.1`, read from `req.socket.remoteAddress`). This stops a peer on the Wi-Fi under `dev:lan`, whose curl sends no Fetch Metadata. The developer's own browser on `http://<mac-ip>:5173` arrives from the LAN address too, so click-to-open works only from `localhost`.
- Its `Sec-Fetch-Site` is `same-origin` (Vite's error overlay) or missing (command-line tools). This stops any web page open in the developer's browser, which could otherwise fire the route at `localhost:5173` with an `<img>`.

The dev origin `http://localhost:5173` (`.claude/launch.json` pins that port) is shared with every other Vite project on the default port. Their pages can open IndexedDB `nep` there, and a service worker one of them registers at `/` can answer this app's dev navigations. Enter only sample data on the dev server.

**Config changes to the scaffold**
- `tsconfig.app.json`:
  - Add `"strict": true`, `"noUncheckedIndexedAccess": true`, `"noImplicitOverride": true`.
  - Set `"types": ["vite/client", "vite-plugin-pwa/client"]`.
  - Keep `erasableSyntaxOnly`. That means no `enum`, no namespaces, no constructor parameter properties; use string-literal unions and `as const` objects instead.
- `.oxlintrc.json`: set plugins to `["react","typescript","oxc","jsx-a11y"]`. Add `no-restricted-globals` for `alert`, `confirm` and `prompt`.
- Remove the scaffold demo files: `src/App.css`, `src/assets/*`, `public/icons.svg`.

---

## 2. Folder structure and module boundaries

```
index.html                  lang="vi", viewport-fit=cover, theme-color, no-flash theme script
vite.config.ts              base './', PWA plugin, vitest projects
public/
  icon.svg, pwa-192x192.png, pwa-512x512.png, maskable-icon-512x512.png, apple-touch-icon-180x180.png
src/
  main.tsx                  boot: styles, fonts, openKV, hydrate, render, registerSW (web only)
  config.ts                 APP_NAME, STORAGE_PREFIX, SCHEMA_VERSION re-export, thresholds
  domain/                   PURE TypeScript. No React, DOM, storage, Date.now or randomness
    types.ts
    time.ts                 DateKey and Minute helpers, logical day
    schedule.ts             schedule sets, coverage, effective-dated lookups
    text.ts                 Vietnamese normalisation, vague/outcome/duration detectors, suggestions
    scorecard.ts            sparse ordering, placeByTime, rating counts
    anchors.ts              eligibility, ranking, chains, cycle check, stack tail
    timeline.ts             buildTimeline (the 24h day view), now marker
    rhythm.ts               never-miss-twice, consistency, reps, calendar cells
    votes.ts                identity vote counts
    accumulation.ts         cumulative reps by week, illustrative compounding
    commands.ts             pure state transitions (AppData, input, ctx) => AppData
    draft.ts                HabitDraft type, step validation, draft → Habit
    validation.ts           AppData and backup-file guards (import, hydrate)
    migrations.ts           migrate(raw) => AppData; one function per version step
    seed.ts                 makeDemoData(today, newId)
    errors.ts               DomainError + codes
    __fixtures__/           v1.sample.json (and one per future schema version)
    *.test.ts
  copy/
    vi.ts                   every UI string (as const object + interpolation functions)
    sentences.ts            plan/stack sentence builders, lowerFirst, placePhrase
    format.ts               formatMin 'HH:mm', formatDateVi ('Thứ Tư, 22/10')
    copy.test.ts            banned-phrase and leakage lint
  store/
    appStore.ts             zustand store: status, data, profile, undo, apply()
    persistence.ts          hydrate, debounced save, flush, cross-tab sync, backups
    selectors.ts            hooks wrapping domain derivations (useTimeline, useHabitStats…)
    draftStore.ts           wizard draft (its own KV key)
  platform/                 the only layer that touches browser or native APIs
    env.ts                  isNative(), platform name
    kv.ts                   KVStore interface + openKV() (idb → localStorage → memory)
    clock.ts                useClock(): { today, nowMin } with rollover, visibility, resume
    haptics.ts              tap(): navigator.vibrate fallback; native adapter in phase 2
    files.ts                exportJson(): Web Share (files) → <a download>; pickJsonFile()
    sw.ts                   PWA registration and update prompt (no-op when native)
    lifecycle.ts            onHide(flush), onResume(refresh); pagehide/visibilitychange
  ui/                       design-system primitives (CSS Modules)
    Button, IconButton, Field, TextInput, TimeInput, Segmented, Chip, Sheet(<dialog>),
    Toast (role=status), StepHeader, EmptyState, ErrorBoundary, VisuallyHidden, Icon
  styles/
    tokens.css              color, type, space, radius, motion, z, safe-area (light + dark)
    base.css                reset, body background, focus-visible, reduced motion
    fonts.ts                subset imports
  app/
    App.tsx                 <Router hook={useHashLocation}>, guards, shell
    AppShell.tsx            safe-area frame, phone-width column, bottom nav
    routes.ts               path constants + typed navigate helpers
  features/
    onboarding/             Intro, ListPass, RatePass
    today/                  TodayScreen, Timeline, EntryRow, HabitRow, RewardRow, NowMarker, CheckButton
    scorecard/              EntrySheet (edit/move/delete with re-anchor)
    wizard/                 WizardLayout, StepIdentity, StepBehavior, StepTiny, StepAnchor, StepLevers, StepReview
    habit/                  HabitSheet, DotCalendar, LoopChain, LeversChecklist, HabitEdit, AdjustDialog
    identities/             IdentitiesScreen, IdentityDetail
    settings/               SettingsScreen, BackupSection, ImportFlow, DemoSection, DaySection
    about/                  AboutMethod
  test/
    setup.ts                jest-dom/vitest, fake-indexeddb/auto, matchMedia stub, dialog polyfill
    a11y.ts                 expectNoAxeViolations(container)
    factories.ts            makeEntry/makeHabit/makeData builders with fixed ids
    renderApp.tsx           renders App with a memory KV and a fixed clock
```

**Dependency rules** (enforced by review, plus one grep test in `domain/purity.test.ts`):
- `domain` imports nothing from outside `domain`.
- `copy` may import types only from `domain`.
- `store` imports `domain`, `platform` and `copy`.
- `features` and `ui` import `store`, `copy` and `ui`. They never import `platform/kv` directly.
- Only `platform/` may touch `window`, `navigator`, `indexedDB`, `localStorage` or `BroadcastChannel`.
- The purity test fails if any non-test file in `src/domain` contains `Date.now(`, `new Date()` with no arguments, `Math.random(`, `localStorage` or `window.`.

---

## 3. Domain types (`src/domain/types.ts`)

```ts
// ---------- primitives ----------
export type Id = string;              // uuid v4
export type ISODateTime = string;     // instant, from Date#toISOString() (UTC)
export type DateKey = string;         // 'YYYY-MM-DD' = civil date of the LOGICAL local day
export type Minute = number;          // integer minutes since local midnight, 0..1439
export type Weekday = 0 | 1 | 2 | 3 | 4 | 5 | 6; // 0 = Chủ nhật (matches Date#getDay)

export type Schedule =
  | { kind: 'daily' }
  | { kind: 'weekdays' }                    // Thứ Hai – Thứ Sáu
  | { kind: 'weekends' }                    // Thứ Bảy, Chủ nhật
  | { kind: 'custom'; days: Weekday[] };    // non-empty, unique, sorted

/** Effective-dated value: applies from `from` (inclusive) until the next version. */
export interface Dated<T> { from: DateKey; value: T }

export type Rating = '+' | '-' | '=';      // helps / works against / neither

// ---------- identity ----------
export interface Identity {
  id: Id;
  statement: string;          // the text after "Tôi là người …", e.g. "đọc sách"
  desiredOutcome?: string;    // optional, collapsed in UI, never primary
  normalGroup?: string;       // post-MVP (Ch 9)
  archivedAt?: ISODateTime;   // archived identities keep their votes
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- scorecard (template of a typical day, NOT a daily log) ----------
export interface ScorecardEntry {
  id: Id;
  order: number;              // sparse (1000, 2000, …); the only source of truth for sequence
  label: string;              // verb-first, user's words: "Pha cà phê"
  kind: 'action' | 'event';   // event = something that reliably happens to me
  timeMin?: Minute;           // optional hint, never required
  durationMin?: number;       // optional, only for drawing blocks and the anchor end time
  location?: string;
  schedule: Schedule;         // default { kind: 'daily' }
  rating: Rating | null;      // null until the rating pass
  ratingNote?: string;
  identityId?: Id;            // optional: votes for (+) / against (−)
  oftenRushed?: boolean;      // "lúc này thường vội": lowers anchor rank
  withoutFail?: boolean;      // confirmed "mọi ngày, không trừ ngày nào": raises anchor rank
  decisive?: boolean;         // post-MVP (Ch 13)
  breakPlanId?: Id;           // post-MVP
  archivedAt?: ISODateTime;   // soft delete; keeps old references resolvable
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- habit (a built habit; positioned in the day by its anchor) ----------
export type AnchorRef =
  | { type: 'entry'; id: Id }   // an observed ScorecardEntry
  | { type: 'habit'; id: Id };  // a consistent built habit (stack chaining)

export interface OneTimeTask {
  id: Id;
  text: string;                       // "Đặt sách lên gối"
  lever: 'obvious' | 'easy' | 'commitment';
  doneAt?: ISODateTime;
  createdAt: ISODateTime;
}

export interface FourLaws {
  motive?: string;                                   // craving (loop view), optional
  obvious?: { cue: string; taskId?: Id };            // visible cue → one-time setup task
  attractive?:
    | { kind: 'bundle'; wanted: string }             // "Sau khi làm, tôi được …"
    | { kind: 'reframe'; text: string };             // "Tôi được … vì …"
  easy?: {
    prep: string;                                    // "Để sẵn giày chạy ở cửa"
    attachToEntryId?: Id;                            // recurring prep chip on an earlier entry
    taskId?: Id;                                     // or a one-time commitment task
  };
  satisfying?: { reward: string };                   // immediate reward that fits the identity
}

export type HabitLifecycle = 'active' | 'paused' | 'retired';

export interface Habit {
  id: Id;
  identityId: Id;                     // exactly one identity
  behavior: string;                   // full version = target phase: "Đọc sách 20 phút"
  levels: Dated<string>[];            // two-minute version over time; last = current bar (non-empty)
  schedules: Dated<Schedule>[];       // last = current; schedules[0].from === startDate
  startDate: DateKey;
  anchor: AnchorRef;
  stackOrder: number;                 // order among habits sharing the same anchor
  location: string;                   // required (implementation intention)
  timeMin?: Minute;                   // undefined = inherit the anchor's end time
  laws: FourLaws;
  tasks: OneTimeTask[];
  lifecycle: HabitLifecycle;
  pauses: { from: DateKey; to?: DateKey }[];  // paused on d if from <= d < to (to = resume day)
  experiment?: boolean;               // post-MVP 'Thử nghiệm'
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  retiredAt?: ISODateTime;
}

// ---------- tracking (only built habits) ----------
export type CheckInKey = `${Id}|${DateKey}`;
export type SkipReason = 'sick' | 'rest' | 'travel' | 'other';
export type Feel = 'tooEasy' | 'right' | 'tooHard';  // post-MVP (Ch 19)

interface CheckInBase {
  habitId: Id;
  date: DateKey;            // logical day it counts for
  loggedAt: ISODateTime;    // real instant of the tap
  tzOffsetMin: number;      // -new Date().getTimezoneOffset() at log time (diagnostics/travel)
  note?: string;
}
export type CheckIn =
  | (CheckInBase & { status: 'done'; size: 'twoMinute' | 'more'; feel?: Feel })
  | (CheckInBase & { status: 'skipped'; reason: SkipReason });
// A scheduled past day with NO check-in is a miss. Misses are derived, never stored.

// ---------- break plan (post-MVP; typed now, always {} in v1, no UI) ----------
export type Need = 'stress' | 'entertainment' | 'connection' | 'avoidance' | 'other';
export interface BreakPlan {
  id: Id;
  entryId: Id;                         // the '−' entry being reduced
  identityId?: Id;
  statement?: string;                  // "Tôi không phải người …" / "Tôi là người …"
  cue: { precedingEntryId?: Id; location?: string; timeMin?: Minute; feeling?: string; people?: string };
  need?: Need;
  needNote?: string;
  invisible: OneTimeTask[];            // inverse 1st law
  unattractive?: { reframe?: string; pointAndCall?: string };  // inverse 2nd law
  difficult: OneTimeTask[];            // inverse 3rd law
  unsatisfying?: { partner?: string; consequence?: string };   // inverse 4th law
  replacementHabitId?: Id;             // anchored to the cue, never to the bad act
  fund?: { name: string };
  events: { date: DateKey; at: ISODateTime; type: 'avoided' | 'slip'; cueNote?: string }[];
  status: 'active' | 'paused' | 'ended';
  reviewOn?: DateKey;
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
}

// ---------- settings + document ----------
export interface Settings {
  dayStartMin: Minute;                 // logical-day rollover, default 240 (04:00)
  theme: 'system' | 'light' | 'dark';
  haptics: boolean;                    // default true
  anchorThreshold: { window: number; minDone: number };  // default 14 / 10
}

export const SCHEMA_VERSION = 1 as const;

export interface AppData {
  schemaVersion: typeof SCHEMA_VERSION;
  rev: number;                         // +1 on every applied command (cross-tab ordering)
  createdAt: ISODateTime;
  updatedAt: ISODateTime;
  settings: Settings;
  identities: Record<Id, Identity>;
  entries: Record<Id, ScorecardEntry>;
  habits: Record<Id, Habit>;
  checkIns: Record<CheckInKey, CheckIn>;
  breakPlans: Record<Id, BreakPlan>;
  progress: {
    listedAt?: ISODateTime;            // listing pass finished
    ratedAt?: ISODateTime;             // rating pass finished or explicitly deferred
    lastExportAt?: ISODateTime;
  };
}

export interface BackupFile {
  kind: 'atomic-habit-backup';
  format: 1;
  appVersion: string;
  exportedAt: ISODateTime;
  data: AppData;                       // carries its own schemaVersion
}

// ---------- wizard draft (separate KV key, never exported) ----------
export interface HabitDraft {
  anchor?: AnchorRef;
  identity?: { existingId: Id } | { statement: string; desiredOutcome?: string };
  behavior?: string;
  schedule?: Schedule;
  twoMinute?: string;
  location?: string;
  timeMin?: Minute;
  laws: FourLaws;                      // tasks are created from these on commit
  confirmedSpareTime?: boolean;        // "Lúc đó bạn thường có 2 phút rảnh không?"
  startedAt: ISODateTime;
}

// ---------- derived (never persisted) ----------
export type TodayState = 'notScheduled' | 'beforeStart' | 'paused' | 'pending' | 'done' | 'skipped';
export type Rhythm = 'onTrack' | 'missedOnce' | 'missedTwice';

export interface HabitStats {
  today: TodayState;
  rhythm: Rhythm;
  totalReps: number;                                 // all-time done check-ins
  recent: { done: number; scheduled: number };       // last 30 scheduled days
  sinceDoubleMiss: { since: DateKey | null; scheduledDays: number };
  canAnchor: { ok: boolean; done: number; needed: number; window: number };
}

export type TimelineItem =
  | { kind: 'entry'; entry: ScorecardEntry; scheduledToday: boolean; prepChips: { habitId: Id; text: string }[] }
  | { kind: 'habit'; habit: Habit; depth: number; anchorLabel: string; timeMin?: Minute;
      stats: HabitStats; isNew: boolean; issues: AnchorIssue[] }
  | { kind: 'reward'; habitId: Id; text: string; unlocked: boolean; depth: number }
  | { kind: 'now'; nowMin: Minute }
  | { kind: 'orphans'; habits: { habit: Habit; stats: HabitStats }[] };

export type AnchorIssue =
  | { code: 'frequencyGap'; days: Weekday[] }        // habit days with no cue
  | { code: 'anchorPaused' }
  | { code: 'locationDiffers'; anchorLocation: string };
```

`src/domain/errors.ts` (explicit fields, because parameter properties are not erasable):
```ts
export type DomainErrorCode =
  | 'NOT_FOUND' | 'ANCHOR_HAS_DEPENDENTS' | 'ANCHOR_CYCLE' | 'ANCHOR_NOT_ELIGIBLE'
  | 'DATE_NOT_LOGGABLE' | 'DRAFT_INCOMPLETE' | 'INVALID_INPUT';
export class DomainError extends Error {
  readonly code: DomainErrorCode;
  readonly detail?: unknown;
  constructor(code: DomainErrorCode, detail?: unknown) { super(code); this.code = code; this.detail = detail; }
}
```

**Deliberate deviations from the research model:**
- The research proposed storing built habits as `ScorecardEntry` rows with `source: 'built'` and `habitId`. I dropped that. A habit's position is derived from `anchor` + `stackOrder`, so there is one source of truth: moving an anchor moves its whole stack, and nothing can drift apart. Chaining uses `AnchorRef { type: 'habit' }`.
- `approxTime: 'HH:mm'` becomes `timeMin: Minute`. Strings exist only at the UI edge, in `copy/format.ts`.
- Schedules and two-minute levels are effective-dated (`Dated<T>[]`). Changing a habit's schedule therefore never rewrites history: last month is still judged against the schedule that applied last month.

---

## 4. Time model (`domain/time.ts`, `domain/schedule.ts`)

**Logical day.** A day runs from `settings.dayStartMin` (default 04:00) to the same time the next day. This matches the book's day: it starts at wake-up, and things done after midnight but before sleep belong to the same day.
```ts
logicalToday(now: Date, dayStartMin: Minute): DateKey
  // m = now.getHours()*60 + now.getMinutes(); k = toDateKey(now)
  // return m < dayStartMin ? addDays(k, -1) : k
```
A check-in at 00:40 counts for the previous date. Changing `dayStartMin` later never moves existing check-ins; stored `DateKey`s are final.

**Day-relative ordering of times.** `dayRel(min, dayStartMin) = (min - dayStartMin + 1440) % 1440`. With this, 23:30 sorts before 00:30. It is used for the "now" marker and for `placeByTime`.

**Helpers.** All pure, with an explicit `Date` passed in when a `Date` is needed at all:
- `toDateKey(d: Date)` reads the local components: `getFullYear()`, `getMonth()+1` and `getDate()`, zero-padded. **Never** use `toISOString().slice(0,10)`. That is UTC, and in Vietnam (UTC+7) it returns yesterday before 07:00.
- `parseDateKey`, `addDays(k, n)`, `diffDays(a, b)` and `weekdayOf(k)` do their arithmetic through `Date.UTC(y, m-1, d)` and the `getUTC*` getters. Date keys are civil dates, so UTC arithmetic is immune to DST and to `86_400_000`-ms assumptions.
- `minutesOf(d: Date)`, `formatMin` and `parseHHmm` (the last two in `copy/format.ts`).
- `isLoggable(date, today) = date === today || date === addDays(today, -1)`. Backfill is limited to yesterday.

**Clock injection.** Domain functions receive `today: DateKey` and `nowMin: Minute` (and, for commands, a `Ctx`). Only `platform/clock.ts` reads the real clock. `useClock()` recomputes:
- every 30 s, aligned to the minute,
- on `visibilitychange` → visible,
- on Capacitor `resume` (phase 2).

Rolling over midnight or `dayStartMin` while the app is open therefore re-renders "today".

**Recurrence.**
```ts
scheduleDays(s: Schedule): ReadonlySet<Weekday>
covers(anchor: Schedule, habit: Schedule): { ok: boolean; gap: Weekday[] }   // anchorDays ⊇ habitDays
scheduleOn(h: Habit, d: DateKey): Schedule        // last schedules[i] with from <= d
levelOn(h: Habit, d: DateKey): string             // same for levels
isPaused(h: Habit, d: DateKey): boolean
isScheduled(h: Habit, d: DateKey): boolean        // d >= startDate && !paused && weekday ∈ scheduleOn(h,d)
```
The display week starts on Monday (Thứ Hai). Storage stays JS `getDay()` numbering.

**Time zones and DST.**
- Vietnam has no DST, but the tests run under `TZ=America/New_York` (DST on 2026-03-08 and 2026-11-01) to catch accidental instant math.
- Travelling across zones: "today" always follows the current local zone, and old keys stay as logged. A day might be skipped or seen twice on a flight day; that is accepted. `tzOffsetMin` on each check-in lets us explain it later.
- Times-of-day are never turned into instants. The only comparison is `nowMin` against `timeMin`, used for the start-date rule and the now marker.

**Start date.** `startDateFor(anchorEndMin | undefined, nowMin, today)` returns `today` when the time is unknown or has not passed yet, and `addDays(today, 1)` otherwise.

**Habit time.** `effectiveTime(habit) = habit.timeMin ?? anchorEnd(anchor)`:
- Entry anchor: `timeMin + (durationMin ?? 0)`.
- Habit anchor: `effectiveTime(anchorHabit) + 2`.
- `undefined` if the time is unknown anywhere along the chain.

**When an anchor moves.** Reordering an entry or changing its time: dependent habits follow automatically, because position is derived. Their time follows too unless `timeMin` was overridden. Location was copied at creation and does not follow; a `locationDiffers` issue appears instead.

**When an anchor's schedule changes.** `timeline` derives `frequencyGap` issues, and the habit sheet shows the days that have no cue. Nothing is changed automatically.

**When an anchor is deleted.** `archiveEntry` throws `ANCHOR_HAS_DEPENDENTS` when active or paused habits hang off the entry. The UI then asks where to move them. The default suggestion is the previous active entry in day order (`suggestReanchor`); the user may pick another or cancel. The entry is soft-deleted (`archivedAt`), so historical references still resolve.

**When an anchor habit is retired.** Its direct dependents are lifted to the retired habit's own anchor, keeping their `stackOrder` after the siblings. The toast explains the move.

**When an anchor habit is paused.** Dependents stay where they are and get an `anchorPaused` issue.

---

## 5. Persistence

**Choice: IndexedDB (via `idb-keyval`) holding one JSON document.**
- localStorage is synchronous, so large JSON writes block the main thread. It is capped at about 5 MB and has had failure modes in private mode.
- IndexedDB is async with a large quota, and `navigator.storage.persist()` applies to it.
- The data is small. Roughly 4 habits × 365 check-ins × 150 B is about 220 KB per year, plus entries. Rewriting the whole document is therefore cheap.
- A single document gives atomic writes, a migration that is one pure function over one object, a backup file with the same shape, and a native adapter that only needs `get` and `set` on strings.
- The value is stored as a JSON **string** (not a structured clone). That way the IndexedDB, localStorage and future native-file adapters are byte-identical.

**KV layer (`platform/kv.ts`)**
```ts
export interface KVStore {
  readonly kind: 'indexeddb' | 'localstorage' | 'memory' | 'native-file';
  get(key: string): Promise<string | undefined>;
  set(key: string, value: string): Promise<void>;
  del(key: string): Promise<void>;
  keys(prefix: string): Promise<string[]>;
}
export function openKV(): Promise<KVStore>;
// probe idb (write/read/delete a probe key, 1500 ms timeout) → probe localStorage → memory
```
Keys, all prefixed `ah:` (from `config.STORAGE_PREFIX`):

| Key | Content |
|---|---|
| `ah:profile` | `'real' \| 'demo'` |
| `ah:data:real` / `ah:data:demo` | `AppData` JSON |
| `ah:draft` | `HabitDraft` JSON |
| `ah:backup:<reason>:<iso>` | raw snapshots, reason ∈ `premigrate`, `preimport`, `corrupt`; keep the newest 3 per reason. Older builds also wrote `prewipe`; a launch deletes any such key it finds, after the old-wipe check in Hydrate step 2 |
| localStorage `ah:theme` | first-paint theme only, read synchronously in `index.html`, wrapped in try/catch |

If the KV falls back to memory, a persistent, polite banner is shown: *"Dữ liệu hiện chỉ được giữ trong phiên này. Bạn có thể xuất bản sao lưu trong Cài đặt."*

**Hydrate (`store/persistence.ts`)**
1. Read `ah:profile`, then `ah:data:<profile>`.
2. If the key is missing, create a fresh `emptyData(ctx)` and send the user to onboarding. A launch on IndexedDB first adopts a document that a localStorage-fallback launch left behind, both when the key is missing and when it holds only an untouched first-run document (SPEC §7 "Storage keys"). The localStorage copies go once the adopted document is stored; when that first write fails, they go after the first later write of the real document that lands. An older build's wipe never touched localStorage, so before it reads the document, whichever profile opens, a launch removes that document when the newest `prewipe` key is later than its `updatedAt` (compared as times): the wipe wins over the rescue. When the `prewipe` keys cannot be listed even after retries, that launch neither adopts the document nor deletes a `prewipe` key, and the next launch checks again.
3. If `JSON.parse` or validation fails, save the raw value under `backup:corrupt`. Enter `status: 'recovery'`, a screen offering *"Tải dữ liệu gốc"* (raw export) and *"Bắt đầu lại"*. Never overwrite silently.
4. If `schemaVersion < SCHEMA_VERSION`, save the raw value under `backup:premigrate`, then `migrate()`, `validate()`, save.
5. If `schemaVersion > SCHEMA_VERSION` (an older cached app meeting newer data), enter `status: 'readOnly'`. Block every write and call `updateSW(true)`. Copy: *"Đã có phiên bản mới của ứng dụng. Tải lại để tiếp tục."*

**Save.**
- The store subscribes to `data`; writes are debounced (300 ms) through `kv.set`.
- `flush()` runs on `visibilitychange` → hidden and on `pagehide`, and on Capacitor `pause` in phase 2. `beforeunload` is not relied on.
- On a failed write (quota or IO): `saveState: 'error'`, a toast *"Chưa lưu được thay đổi gần nhất. Bạn nên xuất bản sao lưu."*, and a retry on the next change.

**Durability on the web.**
- After onboarding completes, call `navigator.storage?.persist?.()` once.
- Safari evicts script-written storage of *non-installed* sites after 7 days without a visit. Settings explain installing to the home screen.
- On iOS, the home-screen app has a **separate** storage container from Safari tabs. Onboarding should therefore happen in the installed app, or be moved over with export and import.

**Cross-tab.**
- After each save, post `{ rev }` on `BroadcastChannel('ah')`.
- A tab that receives a higher `rev` than its own re-hydrates.
- On `visibilitychange` → visible, a tab re-reads storage and adopts it if the stored `rev` is higher.
- A tab still on the localStorage store stops saving and asks for a reload once another tab has moved the data into IndexedDB, since neither tab would read the other's store again (SPEC §7 "Storage keys").
- Validation keeps a `rev` up to 2^52 and restarts a larger one at 2^50, and a rev read from outside the tab counts for at most 2^50, so `rev + 1` always changes the value (SPEC §7 "Import limits").
- Last writer wins, which is acceptable for one person. Capacitor has a single webview, so this path is inert there.

**Migrations (`domain/migrations.ts`)**
```ts
type Migration = (prev: unknown) => unknown;      // vN → vN+1, pure
const MIGRATIONS: readonly Migration[] = [];      // index i migrates schemaVersion i+1 → i+2
export function migrate(raw: unknown): AppData    // loops from raw.schemaVersion up, then validate
```
Rules:
- A shipped migration is never edited.
- Every non-additive shape change bumps `SCHEMA_VERSION` and adds `__fixtures__/v{N}.sample.json`.
- A test migrates every fixture to the current version and validates it.
- Additive optional fields may skip a bump, but they still need a validation default.

**Export / import (`features/settings` + `platform/files.ts`)**
- Export: `BackupFile` JSON, filename `atomic-habit-YYYY-MM-DD.json`.
  - Web: `navigator.canShare({ files })` → `navigator.share`. Otherwise a Blob URL with `<a download>`.
  - Native (phase 2): Filesystem `Cache` + Share.
  - Afterwards set `progress.lastExportAt`.
- Import: `<input type="file" accept="application/json,.json">` (works in a Capacitor webview), then `parseBackup()` → `migrate` → `validate`, then the import limits and the reload check (SPEC §7 "Import limits").
- Show a preview with counts (*"12 việc trong ngày, 3 thói quen, 84 lần đã làm"*) and confirm **replace**. Merge is out of scope for v1.
- A `preimport` backup is written before the replace, and the replace runs only once that copy is stored. When the store has no room for that copy, the import is refused and nothing changes: no older snapshot is deleted to make room. If the copy fits but the new document does not, the import is kept in memory like any failed save: the save-error banner shows and the write is retried. Start over on the recovery screen needs its `corrupt` copy the same way.

**Seed / demo data.**
- `domain/seed.ts: makeDemoData(today, newId): AppData` builds a typical day for a Vietnamese engineer (about 18 entries, mixed ratings, two `event`s), 2 identities, and 3 habits:
  - one on track,
  - one with yesterday missed (`missedOnce`),
  - one stacked on another habit,
  - check-ins spanning 5 weeks, including one `skipped`, one `more`, and one double miss in the past.

  Together these exercise every UI state.
- Demo lives in its own profile (`ah:data:demo`), so it can never mix with real data. Settings → *"Xem dữ liệu mẫu"* switches profile, and the card *"Dữ liệu mẫu"* with *"Thoát"* at the top of Ngày switches back.
- The same factory feeds the tests and the e2e screenshots.

---

## 6. State and data flow

```ts
// store/appStore.ts
interface AppState {
  status: 'loading' | 'ready' | 'readOnly' | 'recovery';
  profile: 'real' | 'demo';
  data: AppData;
  saveState: 'idle' | 'saving' | 'error';
  storageKind: KVStore['kind'];
  undo: { label: string; data: AppData } | null;    // one level, for the toast "Hoàn tác"
  apply<I>(cmd: Command<I>, input: I, opts?: { undoLabel?: string }): AppData; // throws DomainError
  revertUndo(): void;
  switchProfile(p: 'real' | 'demo'): Promise<void>;
  replaceAll(data: AppData): void;                  // import
}
type Ctx = { now: ISODateTime; today: DateKey; nowMin: Minute; tzOffsetMin: number; newId: () => Id };
type Command<I> = (data: AppData, input: I, ctx: Ctx) => AppData;
```

`apply` does the following:
1. Builds `Ctx` from `platform/clock` and `ids`.
2. Runs the pure command.
3. Bumps `rev` and `updatedAt`.
4. Sets state and schedules a save.

Features never mutate `data` directly. Derived data comes from `store/selectors.ts` hooks: `useTimeline()`, `useHabitStats(id)`, `useIdentityVotes()`, `useAnchorCandidates(draft)`. Each wraps a domain function in `useMemo([data, today, nowMin])`. With n < 200 items no further memoisation is needed. Ngày (`buildTimeline`), the plan sheet (`planRecoveries`) and the vote summaries run in about linear time in the size of the document: none walks every day since a habit's start, so a crafted import at the SPEC §7 limits cannot freeze them.

**Commands (`domain/commands.ts`), all `(data, input, ctx) => AppData`**

| Command | Input | Notes |
|---|---|---|
| `addEntry` | `{ label; kind?; timeMin?; afterId? }` | Sparse order. When `timeMin` is set, `placeByTime` positions it |
| `updateEntry` | `{ id; patch }` | Re-runs `placeByTime` if `timeMin` changed |
| `moveEntry` | `{ id; dir: 'up' \| 'down' }` | Accessible reordering (no drag-only interaction) |
| `rateEntry` | `{ id; rating; note? }` | |
| `finishListing` / `finishRating` | `{}` | Sets the `progress.*` timestamps (`finishRating` also covers "Để sau") |
| `archiveEntry` | `{ id; reanchorTo?: AnchorRef }` | `ANCHOR_HAS_DEPENDENTS` if needed |
| `createHabitFromDraft` | `{ draft }` | Validates; creates the identity if new; creates tasks; sets `startDate`, `stackOrder` |
| `checkIn` | `{ habitId; date; size }` | `DATE_NOT_LOGGABLE` outside today/yesterday. Allowed on unscheduled days: counts as a rep and a vote, does not affect rhythm |
| `undoCheckIn` | `{ habitId; date }` | |
| `skipDay` | `{ habitId; date; reason }` | Honest skip; removed from the denominator |
| `pauseHabit` / `resumeHabit` / `retireHabit` | `{ id }` | Retire lifts dependents |
| `shrinkHabit` / `levelUpHabit` | `{ id; twoMinute }` | Appends `levels` from today; level-up is only ever user-initiated |
| `changeSchedule` | `{ id; schedule }` | Appends `schedules` from today |
| `reanchorHabit` | `{ id; anchor }` | Cycle check, eligibility check |
| `completeTask` / `addTask` | `{ habitId; taskId }` / `{ habitId; text; lever }` | |
| `upsertIdentity` / `archiveIdentity` | | |
| `updateSettings` | `Partial<Settings>` | |

---

## 7. Derived logic (pure functions with tests)

### 7.1 Scorecard ordering (`scorecard.ts`)
- `sortedEntries(data)` returns active entries by `order`.
- `orderBetween(a?: number, b?: number)` returns the midpoint, or `last + 1000`. When the gap drops below 1, `rebalance()` reassigns `1000 * i`.
- `placeByTime(entries, id, dayStartMin)` moves an entry with a time between its timed neighbours by `dayRel`. Untimed entries keep their relative order.
- **Time vs order.** The day sequence (`order`) is authoritative, and `placeByTime` keeps times monotonic whenever a time is set. As a result, "ordered by time" and "ordered by sequence" agree. `timeInversions(entries)` flags leftovers (for example after an import) for a gentle UI hint.
- `ratingCounts(entries)` returns `{ plus, minus, neutral, unrated }`. The UI shows counts only (*"6 +, 4 −, 9 ="*), with no score or percentage.

Tests cover: midpoint insert; rebalance; 00:30 placed after 23:00 when `dayStartMin` is 04:00; untimed entries stay put; archived entries are excluded.

### 7.2 Today's agenda: the 24h timeline (`timeline.ts`)
```ts
buildTimeline(data: AppData, today: DateKey, nowMin: Minute): TimelineItem[]
```
1. Take entries in `order`. For each, emit the `entry` item with `scheduledToday` (unscheduled entries are dimmed, not hidden) and `prepChips` (habits whose `laws.easy.attachToEntryId` points at it).
2. Emit its stacked habits depth-first: children grouped by `anchorKey`, sorted by `stackOrder`, then `createdAt`. Active and paused habits are included; retired ones are not.
3. After a habit with `laws.attractive.kind === 'bundle'`, emit a `reward` item (`unlocked` when today is `done`).
4. Insert one `now` item before the first item whose `dayRel(effectiveTime)` is greater than `dayRel(nowMin)`. Items without a time inherit the last known time for this comparison.
5. A `visited` set guards against cycles. Habits whose anchor cannot be resolved go into a final `orphans` group (defensive; normally impossible).

`nextUp(items)` returns the first `pending` habit at or after the now marker, so the screen can scroll to it on open.

Tests cover: a stack two deep; siblings ordered; a bundle reward after its habit; prep chip placement; now-marker placement across midnight; a weekend-only entry dimmed on Monday; an orphan after a corrupted import; that retired habits disappear while their check-ins survive.

### 7.3 Rhythm: never miss twice, without shaming (`rhythm.ts`)
```ts
todayState(h, checkIns, today): TodayState
// paused -> 'paused'; today's check-in done/skipped -> that; before startDate -> 'beforeStart';
// unscheduled -> 'notScheduled'; else 'pending' (SPEC §8.5: the check-in comes before the start date)
rhythm(h, checkIns, today): Rhythm
recent(h, checkIns, today, n = 30): { done: number; scheduled: number }
sinceDoubleMiss(h, checkIns, today): { since: DateKey | null; scheduledDays: number }
totalReps(habitId, checkIns): number
repNumberOn(habitId, date, checkIns): number      // for "Lần thứ 12"
calendarCells(h, checkIns, today, weeks = 5): Cell[] // Mon–Sun grid
canAnchor(h, checkIns, today, threshold): HabitStats['canAnchor']
habitStats(...) : HabitStats                        // composes the above
```

`rhythm` algorithm:
1. If today is `done`, the result is `onTrack`. Showing up today always repairs the rhythm.
2. Otherwise walk backwards from yesterday over **counted days**. A counted day is `isScheduled`, not before `startDate`, not paused, and not `skipped`. Stop at the first `done`, or after 2 misses. The loop is bounded by `startDate` and a hard limit of 3660 iterations.
3. Result: 0 misses gives `onTrack`, 1 gives `missedOnce`, 2 gives `missedTwice`. Today's `pending` is never a miss.

`recent` uses the last 30 counted days up to yesterday, plus today if it is done. Unscheduled days, skipped days and pauses never count as misses, which keeps the statistics frequency-aware. There is no streak that resets to zero. The only "run" metric is `sinceDoubleMiss`, which survives single misses.

UI mapping (strings live in `copy/vi.ts`, neutral tone):

| Rhythm | Card treatment |
|---|---|
| `onTrack` | Nothing extra; *"Lần thứ 12"* after check-in |
| `missedOnce` | Quiet line: *"Hôm nay làm phiên bản 2 phút là đủ."* |
| `missedTwice` | Calm highlight with three actions: *"Thu nhỏ lại"*, *"Đổi việc gắn vào"*, *"Tạm dừng"* (no red, no "chuỗi bị đứt") |

Tests cover:
- each state;
- a weekday habit on Monday with Thursday and Friday missed (`missedTwice`, weekend ignored);
- skipped days transparent;
- pause transparent;
- before `startDate` (a bonus check-in that day reads `done` but never counts in the rhythm);
- a schedule change mid-history judged with the old schedule for old days;
- backfilling yesterday turning `missedTwice` into `missedOnce`;
- done today repairing the rhythm;
- an unscheduled-day bonus rep counting in `totalReps` but not in `recent.scheduled`;
- the 1-day-per-week custom schedule reaching 30 counted days.

### 7.4 Identity votes (`votes.ts`)
```ts
votes(data, identityId, today, days: 7 | 30 | 'all'): number
// count done check-ins with habits[habitId].identityId === identityId and date in (today-days, today]
voteMessage(identity) → copy.vote(identity.statement)  // "+1 phiếu cho người đọc sách"
identitySummaries(data, today): { identity; habits; v7; v30; all }[]
```
Votes are additive and never decrease because of a miss. Retired habits and archived identities keep their votes. Scorecard `−` links to an identity are shown neutrally, with no counter.

### 7.5 Accumulation and the "1%" display (`accumulation.ts`)
- `weeklyReps(h, checkIns, today, weeks = 12): number[]` drives a small bar strip on the habit sheet. These are repetitions, not outcomes.
- `compound(rate: number, days: number) = (1 + rate) ** days` is used **only** in *Về phương pháp* as a static illustration. Tested values: 1.01^365 ≈ 37.78 and 0.99^365 ≈ 0.03.
- **This math is never applied to the user's data and never shown as a projection.** The research flagged growth curves as an anti-pattern (results lag effort), so the explainer is where the "1% idea" lives.

### 7.6 Anchors and stack chains (`anchors.ts`, `text.ts`)
```ts
anchorCandidates(data, draft, today): {
  ranked: Candidate[];            // eligible, best first
  needsOverride: Candidate[];     // frequency gap: selectable with warning listing days without a cue
  unavailable: Candidate[];       // habits not yet consistent (greyed + reason), '−' with active break plan
}
type Candidate = { ref: AnchorRef; label: string; score: number; reasons: CandidateReason[]; gap: Weekday[] };
type CandidateReason = 'withoutFail' | 'sameLocation' | 'naturalPair' | 'decisive'
  | 'vague' | 'oftenRushed' | 'frequencyGap' | 'notConsistent' | 'activeBreakPlan';
```
- **Enforced:**
  - Only observed entries (actions or events) and habits passing `canAnchor` qualify. The default is ≥10 done of the last 14 counted days.
  - Frequency coverage is a filter, with an override path.
  - Position is always "after".
  - No cycles: `wouldCycle(data, habitId, anchor)` walks up the anchors.
- **Scoring:** `withoutFail` +3, `sameLocation` +2, `naturalPair` +1, `decisive` +1, `oftenRushed` −3, `vague` −5 (vague anchors also trigger *"Chính xác là ngay sau hành động nào?"*).
- `stackTail(data, anchor)`: if the anchor already carries habits, return the last habit of the deepest chain. The picker suggests *"Gắn sau 'Đọc 1 trang'"* to keep chains unambiguous.
- `stackChain(data, habitId): [ScorecardEntry, ...Habit[]]` provides the sentence *"Sau khi pha cà phê → thiền 1 phút → viết 1 dòng"*.
- `suggestReanchor(data, entryId)` returns the previous active entry.

`text.ts`:
- `normalizeVi(s)`: NFC, trim, lowercase. `foldVi(s)`: NFD, strip `\p{M}`, `đ→d`. This lets *"buoi sang"* match *"buổi sáng"*.
- `isVagueAnchor(label)` matches: buổi sáng/trưa/chiều/tối, giờ nghỉ trưa, sau giờ làm, khi/lúc rảnh, lúc nào đó, cuối ngày, đầu ngày.
- `looksLikeOutcome(text)` matches: digits with kg/cân/triệu/tr/đồng/đ/$/%/km; deadline phrases (trước ngày, trong vòng, cuối năm/tháng); outcome verbs (giảm, đạt, kiếm, tăng) followed by digits. It only warns.
- `exceedsTwoMinutes(text)` matches `(\d+)\s*(phút|ph|p|')` above 2, or any `giờ|tiếng|h` duration.
- `suggestTwoMinute(behavior)` uses a first-verb table: đọc → "Mở sách, đọc 1 trang", chạy → "Mang giày chạy", viết → "Viết 1 câu", thiền → "Ngồi thở 3 hơi", tập → "Trải thảm tập", học → "Mở bài học", dọn → "Dọn 1 món đồ", with a generic fallback.
- `naturalPair(anchorLabel, behavior)` uses a small keyword-pair table.
- `rewardMayConflict(reward, identity)` is a soft hint only.

Every detector is tested with diacritics, without diacritics, and with NFD input.

### 7.7 Wizard draft (`draft.ts`)
- `stepOrder = ['identity','behavior','tiny','anchor','levers','review'] as const`. The required path is 5 screens; `levers` is skippable with one tap.
- `validateStep(step, draft, data)` returns `{ ok; errors: FieldError[]; warnings: Warning[] }`. Errors block, warnings never do.
- `canCommit(draft)` requires an identity, `behavior`, `twoMinute`, `anchor`, `location` and `schedule`.
- `draftToHabit(draft, data, ctx)`:
  - fills `startDate` through `startDateFor`;
  - fills `stackOrder` (after existing siblings);
  - creates tasks from `obvious`/`easy`;
  - prefills location from the anchor;
  - leaves `timeMin` undefined unless the user edited it.
- `oneAtATimeNudge(data, today)` is true if any habit started within the last 14 days. The review card shows a calm note, and saving is never blocked.

---

## 8. Routing and screens

Hash routing (`#/…`) with wouter, and no query strings. Wizard context lives in `draftStore`, which survives a reload because it is persisted.

| Path | Screen | Guard |
|---|---|---|
| `/` | Ngày của bạn (timeline, one-tap check-off) | No active entries → `/onboarding` |
| `/onboarding` | Intro: *"Kể lại một ngày bình thường, từ lúc thức dậy"* | |
| `/onboarding/list` | Pass 1: fast add (Enter adds, optional time chip, observation quick-chips the user taps) | |
| `/onboarding/rate` | Pass 2: +/−/= with the question *"Việc này có giúp bạn trở thành người bạn muốn không?"*, or *"Để sau"* | |
| `/entry/:id` | EntrySheet over `/`: edit, move, rate, delete with re-anchor dialog | |
| `/new/:step` | Wizard steps | Scorecard not rated or deferred → back to `/`. Empty scorecard → `/onboarding/list` |
| `/habit/:id` | HabitSheet over `/`: loop chain, Bốn đòn bẩy, dot calendar, reps, adjust actions | |
| `/habit/:id/edit` | Edit any field | |
| `/identities` | Bạn đang trở thành (votes 7/30) | |
| `/identities/:id` | Identity detail | |
| `/settings` | Sao lưu, Khôi phục, Ngày mới bắt đầu lúc, Giao diện, Rung, Dữ liệu mẫu, Xoá dữ liệu | |
| `/about` | Về phương pháp (paraphrased cards; empty sections use *"Nội dung đang được biên soạn và sẽ sớm cập nhật"*) | |

- **Entry point for the wizard:** every entry row has *"+ Thêm thói quen sau việc này"*, which calls `startDraft({ anchor })` and navigates to `/new/identity`. It appears only after the rating pass is done or deferred. The bottom nav has 3 tabs: Ngày của bạn, Bạn đang trở thành, Cài đặt.
- **Sheets:** `/`, `/entry/:id` and `/habit/:id` all render `TodayScreen`, and the sheet routes additionally open a `<dialog>`. Closing it navigates back, so the Android back button works for free in phase 2.
- **Check-off:** one tap on `CheckButton` (`aria-pressed`) gives haptics, a 200 ms scale animation (none under reduced motion), and a toast with `+1 phiếu cho người …` · *Lần thứ N* · *Hoàn tác*. A secondary control on the row opens *"Hôm nay làm nhiều hơn"* and *"Bỏ qua hôm nay"* (with a reason). Yesterday is reachable from the habit sheet only.

---

## 9. PWA and Capacitor readiness

**`index.html`**
```html
<html lang="vi">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, interactive-widget=resizes-content">
<meta name="theme-color" media="(prefers-color-scheme: light)" content="#…">
<meta name="theme-color" media="(prefers-color-scheme: dark)" content="#…">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<link rel="apple-touch-icon" href="./apple-touch-icon-180x180.png">
<script>/* try { read localStorage 'ah:theme' → set <html data-theme> } catch {} */</script>
```
Do **not** set `maximum-scale` or `user-scalable=no`.

**Content-Security-Policy.** `build/csp.ts` (`cspPlugin()`, `apply: 'build'`) writes the policy into `index.html` as a `<meta http-equiv>` right after `<meta charset>`, so it precedes every script. The dev server gets none, since its React Refresh preamble is inline script.
```
default-src 'none'; script-src 'self' 'sha256-…'; style-src 'self'; img-src 'self'; font-src 'self';
connect-src 'self'; manifest-src 'self'; worker-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'
```
- The `sha256-…` source is computed on every build from the inline theme script in the final HTML, after CRLF is turned into LF as a browser's parser does. Editing the snippet therefore never ships a stale hash. The plugin has `enforce: 'post'` with a post-order hook and sits after `VitePWA(...)` in `plugins`, so it hashes the HTML after vite-plugin-pwa's own post hook. It throws when `<meta charset>` is missing, rather than ship a page without the policy.
- No `'unsafe-inline'` or `'unsafe-eval'` anywhere. React writes style props through CSSOM, which CSP does not govern; if a dependency ever calls `setAttribute('style')`, add `style-src-attr 'unsafe-inline'` rather than widening `style-src`. If a small asset is ever inlined as a `data:` URI (`build.assetsInlineLimit`), set that limit to 0 or add `data:` to that one directive. `form-action 'none'` holds because the only form calls `preventDefault` first.
- No Trusted Types: `require-trusted-types-for 'script'` refuses workbox-window's `register('./sw.js')`.
- What it does: injected or inline script is refused, and code running in the page cannot send data to another host with `fetch`, `sendBeacon`, an image pixel or a WebSocket. It cannot stop a top-level navigation (`location = …`), and a compromised build tool can rewrite the meta itself, so it is containment, not a guarantee.
- A `<meta>` policy cannot carry `frame-ancestors`, `sandbox` or reporting; the host sends `frame-ancestors` as a header (Deploy, below).
- `build/csp.test.ts` checks the hash against jsdom's parser, the CRLF case, the meta's place before the first script, the absence of `unsafe-*` and Trusted Types, `enforce: 'post'`, and the throw without a charset.

**`vite.config.ts` (essentials)**
```ts
/// <reference types="vitest/config" />
export default defineConfig({
  base: './',                       // relative assets: any static host and Capacitor webDir
  plugins: [
    react(),
    VitePWA({
      registerType: 'prompt',
      injectRegister: false,        // registered manually in platform/sw.ts, web only
      includeAssets: ['icon.svg', 'apple-touch-icon-180x180.png'],
      manifest: {
        id: './', name: APP_NAME, short_name: APP_NAME, lang: 'vi', dir: 'ltr',
        start_url: './', scope: './', display: 'standalone', orientation: 'portrait',
        background_color: '#…', theme_color: '#…',
        icons: [
          { src: 'pwa-192x192.png', sizes: '192x192', type: 'image/png' },
          { src: 'pwa-512x512.png', sizes: '512x512', type: 'image/png' },
          { src: 'maskable-icon-512x512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
      workbox: {
        globPatterns: ['**/*.{js,css,html,svg,png,webmanifest}', '**/*-{latin,vietnamese}-*.woff2'],
        cleanupOutdatedCaches: true,
        navigateFallback: 'index.html',
      },
      devOptions: { enabled: false },
    }),
    cspPlugin(),                    // build only, after VitePWA: hashes the final HTML (build/csp.ts)
    guardOpenInEditor(),            // dev only: 403 on /__open-in-editor unless loopback and same-origin or no header (build/devGuards.ts)
  ],
  // no server.host: dev and preview stay on localhost; `npm run dev:lan` for the phone
  test: {
    projects: [
      { extends: true, test: { name: 'domain', environment: 'node',
          include: ['src/domain/**/*.test.ts', 'src/copy/**/*.test.ts', 'build/**/*.test.ts'] } },
      { extends: true, test: { name: 'ui', environment: 'jsdom',
          include: ['src/**/*.test.tsx', 'src/store/**/*.test.ts', 'src/platform/**/*.test.ts'],
          setupFiles: ['src/test/setup.ts'] } },
    ],
    coverage: { include: ['src/domain/**'], thresholds: { lines: 90, branches: 85 } },
  },
});
```
- `platform/sw.ts` calls `registerSW` from `virtual:pwa-register`, guarded by `!isNative() && 'serviceWorker' in navigator`. `onNeedRefresh` shows a toast *"Đã có bản cập nhật · Tải lại"*. The toast is never shown while `location.hash` starts with `#/new/`.
- There is no runtime caching, because the app makes no network requests.
- `APP_NAME` lives in `src/config.ts` as the single place to change the product name (proposed working name: *"Từng chút"*).

**Deploy (static host)**

The host is Netlify (2026-11-06): `netlify.toml` holds the build settings (`npm run build`, publish `dist`, `NODE_VERSION` 24.22.2, which ships npm 11.19.1) and `public/_headers` the response headers. The rules below hold for any host.

1. **A dedicated origin only:** its own subdomain (`nep.<domain>`), a custom domain, or a per-project host subdomain (`<project>.pages.dev`, `<project>.netlify.app`). Never a path on a shared origin such as `<user>.github.io/<repo>/`. IndexedDB `nep`, localStorage `nep:*`, `BroadcastChannel('nep')` and service-worker registrations belong to the origin, not the path, so any other page on a shared origin can read, overwrite or wipe the whole history. A service worker that page registers at `/` also controls Nếp's first visit. `base: './'` stays, for Capacitor.
2. **No host-injected script:** turn off any analytics, beacon or snippet injection the host offers. The CSP refuses such a script, but the service worker would still precache the injected `index.html`. Keep access-log retention minimal. On Netlify: leave Site configuration → Build & deploy → Post processing → Snippet injection empty, and turn off the Netlify Drawer (collaboration toolbar) on deploy previews, which injects a script into their `index.html`.
3. **What the host sees:** user data never leaves the device. `registerSW({ immediate: true })` does make the browser fetch `sw.js` from the host to check for updates on launches while online, so the host learns the IP address, user agent and time of each app open. Docs and copy that say nothing leaves the device mean the user's data, not this.
4. **Headers the host must send**, written in `public/_headers` (Netlify syntax; the file has no extension, so the precache globs skip it). Each path gets `Cache-Control` from one rule only, so the result is the same whether Netlify merges or overrides a header that several matching rules set:

   | Header | Value |
   |---|---|
   | `Content-Security-Policy` | `frame-ancestors 'none'` and nothing else. A `<meta>` cannot carry it. Never copy the meta policy here: both are enforced, and a static `sha256` in a header goes stale on the next theme-script edit and blocks the script while the build-computed meta is still right |
   | `X-Frame-Options` | `DENY` |
   | `X-Content-Type-Options` | `nosniff` |
   | `Referrer-Policy` | `no-referrer` |
   | `Permissions-Policy` | `camera=(), microphone=(), geolocation=(), payment=(), usb=(), display-capture=(), web-share=(self), clipboard-write=(self)` |
   | `Cross-Origin-Opener-Policy` | `same-origin` (no popup is opened, and Web Share and the clipboard are unaffected) |
   | `Cache-Control` | `no-cache` on `index.html`, `sw.js` and `manifest.webmanifest`; `public, max-age=31536000, immutable` on `assets/*` and `workbox-*.js` |
   | `Strict-Transport-Security` | `max-age=31536000`, HTTPS only, with plain HTTP redirected |

   The cache rules matter because Workbox fetches revisioned precache entries with `cache: 'reload'`, which skips the browser's HTTP cache but not a CDN. A CDN that keeps `index.html` can hand a new service worker an old `index.html` that points at hashed assets the deploy already removed, and the app is then blank offline until the CDN entry expires. A cached `sw.js` delays every update the same way. `navigateFallback: 'index.html'` answers every navigation in scope, so if other pages ever share the app's path tree, list them in `navigateFallbackDenylist`.
5. **Check after every deploy:**
   - `curl -sI https://<host>/` shows every header above, with exactly one `strict-transport-security` line holding a single `max-age` (the file's value replaces Netlify's default rather than joining it), and `curl -sI https://<host>/sw.js` shows `Cache-Control: no-cache`.
   - `curl -s https://<host>/index.html` is byte-identical to `dist/index.html`, so nothing was injected. The production URL's path is `/` on an origin that serves nothing else.
   - In Chrome and in iOS Safari, onboarding, Ngày, Bản thân and Cài đặt log no CSP violation, and DevTools → Application → Service Workers shows `sw.js` activated.
6. **Capacitor (phase 2):** the same `dist` runs under `capacitor://localhost` on iOS and `https://localhost` on Android. `'self'` is expected to match both, and the native bridge is injected as a user script that the page CSP does not govern. Smoke-test the first iOS simulator build and read its console. Only if it shows CSP refusals, add `capacitor://localhost` to the refused directives behind a build flag in `build/csp.ts`; do not add it ahead of time. The service worker is off natively, so `worker-src` does not apply there.

**Capacitor readiness rules (v1 code must already follow these)**
1. Hash routing plus `base: './'`, so it works under `capacitor://localhost`, `https://localhost` and static hosting.
2. Only `platform/*` touches device APIs, and each module has a web implementation plus a fallback:
   - haptics: `navigator.vibrate?.(10)`, otherwise no-op;
   - share: Web Share with files, then download;
   - storage: the `KVStore` interface.

   Phase 2 adds `platform/native/*` adapters, loaded with `await import()` when `isNative()`. `isNative` is `globalThis.Capacitor?.isNativePlatform?.() === true`, so there is no compile-time dependency in v1.
3. Never `alert/confirm/prompt` (lint-enforced). Never `beforeunload`. Never `window.open`. Never push notifications in v1.
4. Native storage in phase 2 is a `native-file` KV backed by `@capacitor/filesystem`, `Directory.Data`, `ah-data-<profile>.json`, written as a temp file then renamed. The reason: the OS may purge WKWebView storage under pressure, and the Data directory is not purged. The web and native origins do not share data, so moving data means export on one and import on the other.
5. Service worker disabled when native. Fonts are bundled.
6. Safe area: the shell uses `padding: max(env(safe-area-inset-top), var(--native-inset-top, 0px))` and the same for the other sides. A native StatusBar/SystemBars adapter can set `--native-inset-*` if an Android WebView reports `env()` as 0.
7. Layout uses `100dvh`. Inputs use 16px or larger (no iOS zoom). `touch-action: manipulation` on controls.
8. Lifecycle: `platform/lifecycle.ts` exposes `onHide(flush)` and `onResume(refreshClock)`. Web wires them to `visibilitychange`/`pagehide`. Native wires `App` `pause`/`resume`, and `backButton` closes an open `<dialog>` first, then calls `history.back()` or minimises.
9. IDs via `getRandomValues` fallback (see section 0). No `crypto.subtle` requirement.

**Phase 2 steps (not now):** add the Capacitor packages, `capacitor.config.ts` (`appId` placeholder, `webDir: 'dist'`), `npx cap add ios android`, the native adapters, set the iOS deployment target to 16, generate splash and icons from `public/icon.svg`, and run the CSP smoke test on an iOS simulator (Deploy, item 6).

---

## 10. Styling, tokens and fonts

- `styles/tokens.css` defines every color, type, space, radius, shadow, motion and z-index value on `:root`.
  - Dark values go under `@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {…} }` and again under `:root[data-theme="dark"]`.
  - `body` gets an explicit `background: var(--color-bg)`.
  - Ratings use three **neutral** hues plus symbols (no red/green). Rhythm states use shape and wording, not alarm colors.
- Components use CSS Modules (`*.module.css`). There are no global class names except in `base.css`.
- Layout: `.app` is `max-width: 430px; margin-inline: auto`, with a 16px side gutter and no horizontal scroll. On desktop it shows as a centered phone column.
- Vietnamese typography: body `line-height` of 1.5 or more, so stacked diacritics (ệ, ỗ) don't collide. Headings 1.25 or more. `font-variant-numeric: tabular-nums` for times and counts.
- **Fonts (`styles/fonts.ts`)**, loading only the latin and vietnamese subsets:
  ```ts
  import '@fontsource/be-vietnam-pro/latin-400.css';
  import '@fontsource/be-vietnam-pro/vietnamese-400.css';
  import '@fontsource/be-vietnam-pro/latin-500.css';
  import '@fontsource/be-vietnam-pro/vietnamese-500.css';
  import '@fontsource/be-vietnam-pro/latin-600.css';
  import '@fontsource/be-vietnam-pro/vietnamese-600.css';
  import '@fontsource-variable/fraunces/opsz.css';  // all subsets declared via unicode-range;
                                                    // only latin/vietnamese files are precached
  ```
  - The vietnamese subset covers Ă Đ Ĩ Ũ Ơ Ư, the combining marks and U+1EA0–1EF9. The latin subset covers the rest.
  - Tokens: `--font-ui: 'Be Vietnam Pro', system-ui, sans-serif; --font-display: 'Fraunces Variable', Georgia, serif;`
  - The display face is a design choice that can be swapped. The loading mechanism and subset rule are fixed.

---

## 11. Accessibility

- Semantics:
  - The timeline is an `<ol>`, each item an `<li>` with `<time>`.
  - A stacked habit's accessible name includes its anchor: *"Sau khi pha cà phê: Ngồi thở 3 hơi"*.
  - Each screen has one `<h1>`. On wizard step change, focus moves to it (`tabIndex={-1}`).
- Check-off is a `<button aria-pressed>` with the name *"Đã làm: Mở sách, đọc 1 trang"*. Toasts and the vote message use `role="status"` (polite). Errors use `aria-invalid` + `aria-describedby`.
- The rating control is a radio group whose labels carry text (*Giúp ích / Cản trở / Trung tính*), with +/−/= as decoration. Meaning never relies on color alone. Dot-calendar cells encode state by shape (filled, ring, dash, blank) and carry `aria-label`s like *"Thứ Ba 21/10: đã làm"*.
- Reordering uses *Lên* / *Xuống* buttons. Sheets use `<dialog>`, which gives focus trap, Esc and inert background.
- Touch targets are at least 44×44 px. Visible `:focus-visible` rings. AA contrast in both themes. Layout survives 200% text (rem-based). `prefers-reduced-motion` turns animations into instant state changes.
- oxlint `jsx-a11y`, axe in component tests, and an optional Playwright + axe pass at 390×844 in light and dark (the only place color contrast is checked, since jsdom has no layout).

---

## 12. Testing plan

| Layer | Tool | What |
|---|---|---|
| Domain unit (node) | Vitest | Every function in section 7, plus commands, migrations (fixtures), validation (malformed, newer version, missing fields), seed (passes validation, renders every rhythm state), purity grep test. The `build/*.test.ts` files run here too: the CSP policy and hash (`csp.test.ts`), the `/__open-in-editor` guard (loopback and Fetch Metadata), the localhost-only dev and preview servers and the `devEngines` ranges (`devGuards.test.ts`) |
| Time zones | `test:tz` (`TZ=America/New_York`) | `toDateKey`, `logicalToday`, `addDays` across DST days, month and year ends, 2028-02-29 |
| Copy lint | Vitest over `copy/vi.ts` | Bans guilt or progress-leak phrases: *đừng bỏ cuộc, thất bại, làm hỏng, chuỗi bị, 21 ngày, 66 ngày, TODO, đang phát triển, sắp ra mắt, coming soon, lorem*. Every string non-empty |
| Store + persistence | jsdom + `fake-indexeddb/auto` | Hydrate empty / migrated / corrupt / newer-version, debounced save + flush, profile switch, undo, export → import round trip equality |
| Components | Testing Library + user-event | Onboarding list (Enter adds, splits nothing automatically), rating summary counts, wizard happy path in 5 screens, wizard blocks without location, vague-anchor prompt, frequency override warning lists days, check-off is one tap and shows the vote, `missedTwice` actions, delete anchor → re-anchor dialog |
| a11y | `test/a11y.ts` (axe-core, `color-contrast` disabled in jsdom) | Every screen in `renderApp` with seed data |
| e2e (optional) | Playwright 1.64 + @axe-core/playwright on `vite preview` | Mobile viewport, offline reload after first visit, install manifest present, contrast light/dark |

Conventions:
- The clock is injected. UI tests use `renderApp({ now: '2026-10-22T07:30:00+07:00' })` with a memory KV.
- Factories in `test/factories.ts` use fixed ids, which keeps snapshots out and assertions explicit.

---

## 13. Build order (one engineer, end to end)

Each step ends green on `npm run check`.

**M0 Setup**
1. `.npmrc` (`save-exact=true`, `min-release-age=14`, `ignore-scripts=true`, `allow-git=none`), `package.json` pins, `devEngines` and scripts, then `npm ci` (section 1).
2. `tsconfig.app.json` strict flags, `.oxlintrc.json` (+jsx-a11y), `vite.config.ts` (base, PWA, test projects).
3. `index.html` (lang, viewport, theme script). Delete scaffold assets. `src/config.ts`.
4. `src/test/setup.ts`, `src/test/a11y.ts`.

**M1 Domain core (no UI)**

5. `domain/types.ts`, `domain/errors.ts`
6. `domain/time.ts` + tests (both TZs)
7. `domain/schedule.ts` + tests
8. `domain/text.ts` + tests
9. `domain/scorecard.ts` + tests
10. `domain/rhythm.ts` + tests
11. `domain/votes.ts`, `domain/accumulation.ts` + tests
12. `domain/anchors.ts` + tests
13. `domain/timeline.ts` + tests
14. `domain/draft.ts` + tests
15. `domain/commands.ts` + tests
16. `domain/validation.ts`, `domain/migrations.ts`, `__fixtures__/v1.sample.json` + tests
17. `domain/seed.ts` + test; `domain/purity.test.ts`

**M2 Copy**

18. `copy/format.ts`, `copy/sentences.ts`, `copy/vi.ts`, `copy/copy.test.ts`

**M3 Platform + store**

19. `platform/env.ts`, `platform/kv.ts` (+ test with fake-indexeddb and probe fallbacks)
20. `platform/clock.ts`, `platform/lifecycle.ts`, `platform/haptics.ts`, `platform/files.ts`
21. `store/persistence.ts`, `store/appStore.ts`, `store/draftStore.ts`, `store/selectors.ts` + tests

**M4 Shell and design system**

22. `styles/tokens.css`, `styles/base.css`, `styles/fonts.ts`
23. `ui/*` primitives (Button, Field, Segmented, Chip, Sheet, Toast, StepHeader, EmptyState, ErrorBoundary with "Tải dữ liệu gốc")
24. `app/routes.ts`, `app/AppShell.tsx`, `app/App.tsx`, `main.tsx` (hydrate → render; loading and recovery states)

**M5 Core moment 1: "what my 24h looks like"**

25. `features/onboarding/*` (Intro, ListPass, RatePass) + tests
26. `features/today/*` (Timeline, EntryRow, NowMarker) + `features/scorecard/EntrySheet` (edit, move, delete/re-anchor) + tests

**M6 Core moment 2: "how I add a habit"**

27. `features/wizard/*` (layout + 6 steps, anchor picker using `anchorCandidates`, live sentence, review) + tests
28. `features/today/HabitRow`, `CheckButton`, `RewardRow`, toast + undo + tests
29. `features/habit/*` (sheet, LoopChain, LeversChecklist, DotCalendar, AdjustDialog, edit) + tests

**M7 Supporting screens**

30. `features/identities/*` + tests
31. `features/settings/*` (backup/export, import preview, demo profile, day start, theme, a wipe that keeps no copy on the device) + tests
32. `features/about/AboutMethod` (paraphrased content, illustrative `compound`)

**M8 PWA, a11y, polish**

33. `public/icon.svg` → `npm run icons` → commit PNGs. `platform/sw.ts` and the update toast. Production CSP plugin (`build/csp.ts`) and the dev `/__open-in-editor` guard (`build/devGuards.ts`).
34. axe pass on all screens. Optional Playwright e2e (mobile viewport, offline reload, light/dark contrast).
35. README: run, test, backup advice, the Capacitor phase-2 checklist from section 9.

**Out of v1 scope, schema already reserved:** BreakPlan flow and avoidance tracker, habit contract and share card, Goldilocks feel rating, weekly review, decisive-moment stars, experiment tag, social-norm field. None of these appear in the UI, not even as placeholders.