# Build contract for v1

`docs/SPEC.md` is the product and technical source of truth. `docs/ARCHITECTURE.md` fills in details the
spec refers to as "architecture §N" (persistence, PWA, Capacitor rules), except where SPEC §0 overrides it.

The repository already contains a typed skeleton: every module exists with its final exported names and
signatures, and unwritten bodies call `pending('name')` (from `src/domain/errors.ts`), which throws
`not implemented: name`. Your job is to replace those bodies in the files you own. Several engineers work
at the same time on different files.

## Ownership

| Owner | Files (create any new files you need inside your folders) |
|---|---|
| domain-core | `src/domain/{text,scorecard,votes,validation,migrations,seed}.ts`, `src/domain/__fixtures__/`, tests for those plus `time.test.ts`, `schedule.test.ts`, `accumulation.test.ts`, `purity.test.ts`. You may fix bugs in `time.ts` / `schedule.ts` (written by the lead) if your tests find any. |
| domain-logic | `src/domain/{rhythm,anchors,timeline,draft,commands}.ts` and their tests |
| platform | `src/platform/{kv,device}.ts`, `src/store/persistence.ts`, `src/app/StatusScreens.tsx`, `src/ui/ErrorBoundary.tsx`, `src/copy/{format,sentences}.ts`, `src/copy/copy.test.ts`, `src/copy/vi/status.ts`, `vite.config.ts` (PWA plugin only), `public/` PNG icons, tests under `src/platform/`, `src/store/`, `src/copy/` |
| design-system | `src/styles/*`, `src/ui/*` (except ErrorBoundary), `src/app/AppShell.tsx`, `src/app/TabBar.tsx`, `public/icon.svg` |
| onboarding | `src/features/onboarding/*`, `src/copy/vi/onboarding.ts` |
| today | `src/features/today/*`, `src/features/scorecard/*`, `src/copy/vi/today.ts` |
| wizard | `src/features/wizard/*`, `src/copy/vi/wizard.ts` |
| habit | `src/features/habit/*`, `src/copy/vi/habit.ts` |
| rest | `src/features/{identities,settings,about}/*`, `src/copy/vi/{identities,settings,about}.ts` |

Lead-owned (read-only for everyone): `src/domain/types.ts`, `src/domain/errors.ts`, `src/domain/empty.ts`,
`src/domain/time.ts`, `src/domain/schedule.ts`, `src/platform/{clock,env,ids}.ts`, `src/store/{appStore,draftStore,uiStore,selectors}.ts`,
`src/app/{App.tsx,routes.ts}`, `src/copy/vi.ts`, `src/copy/vi/common.ts`, `src/config.ts`, `src/main.tsx`,
`index.html`, `tsconfig*.json`, `package.json`, `src/test/setup.ts`.

Never edit a file you do not own. If a contract is wrong or missing something, work around it inside your
own files (local helpers built on the public API) and list the request under "Contract requests" in your
final report. Do not install packages.

## Rules

- TypeScript strict with `noUncheckedIndexedAccess`; no `any`, no non-null `!` on lookups you can check.
  `erasableSyntaxOnly`: no enums, namespaces or constructor parameter properties.
- Domain (`src/domain`, non-test) is pure: no `Date.now()`, argless `new Date()`, `Math.random()`, `window`,
  `document`, `localStorage`. It imports nothing from outside `src/domain`.
- Only `src/platform` touches `window`, `navigator`, `indexedDB`, `localStorage`, `BroadcastChannel`.
  Features call store functions (`apply(command, input)`, persistence helpers, draft helpers) and hooks from
  `src/store/selectors.ts`. Never `alert/confirm/prompt`, `window.open` or `beforeunload`.
- Every UI string lives in `src/copy/vi/*` (your area file, or `common.ts` which you may read but not edit)
  and is read as `vi.<area>.<key>`. No Vietnamese literals in `.tsx`. Strings with values are functions.
  Copy rules: SPEC §10 "Copy lint" (banned words, "Thỏa/Xóa/khỏe/Hủy" spelling, no " · ", no " — ", no
  ALL-CAPS words, no `%` outside about). Exact copy is given in SPEC §4 and §5; use it verbatim.
- Styling: CSS Modules next to the component (`Name.module.css`), only the tokens from SPEC §9
  (`var(--color-…)`, `var(--text-…)` used as `font: var(--text-body)`, `--space-*`, `--radius-*`, `--dur-*`).
  No raw hex outside `tokens.css`. No uppercase transforms, no letter-spacing changes, no gradients except the
  ô-li grid, no shadows except sheets and the jump pill. Touch targets >= 44px; check controls 48px.
  Respect `prefers-reduced-motion`.
- Accessibility: one `<h1>` per screen, labelled controls, `aria-describedby` for hints and errors, focus
  visible, dialogs via `ui/Overlay` (native `<dialog>`).
- Navigation: `useNav()` from `src/app/routes.ts` (`go`, `back`) and `paths`. Sheets close with `back()`.
- Toasts: `showToast` from `src/store/uiStore.ts`. Undo: pass `{ undoLabel }` to `apply` and offer
  `revertUndo()` from the toast.

## Checking your work

- Typecheck without build mode (other engineers run it at the same time):
  `npx tsc -p tsconfig.app.json --noEmit 2>&1 | grep -v -E 'TS6133|TS6196'`
  (unused-parameter warnings come from other people's unfinished stubs). Your own files must be clean,
  including TS6133.
- Tests: `npx vitest run <your test files>`. Code owned by others may still throw `not implemented: …`;
  that is expected while they work. Do not stub around it and do not edit their files. Re-run before you
  finish.
- Do not start dev servers.

## Final report

Reply with: files written; test results (counts); any `pending(` left in your files (should be none);
deviations from the spec and why; contract requests; known gaps.
