## Unreleased

### Added

- Shared demo flows served at https://fannyflows.dev/flows/field-desk/v1/ (from demo-flows v1.0.0).
- Website: Fanny Web as Playwright’s companion (Fanny writes and shows
  your flows inside the app; Playwright runs them in CI), with a
  `runFannyFlow` example and shared demo-flows note on `/web/`.
- Website: Demo mode as the lead story on `/web/` and the landing;
  compare page vs interactive demo tools (`/compare/demo-tools/`).

### Changed

- Screenshot workflow commits now use a noreply address.
- The published package no longer includes the website sources.
- Fanny Web live demo: HUD Tools match Flutter (Inspect finders,
  Accessibility X-Ray, Ghost finger) behind the Fanny flag (6cfd412).
- Website: Fanny Web package names are `@fannyflows/web` and
  `@fannyflows/mcp` (not on npm yet; install from GitHub).
- Website: simplify the landing page to seven short sections with more
  whitespace and fewer CTAs.
- Fanny Web live demo: Run All summary exports Cucumber Messages NDJSON
  (35681c2); docs note both Flutter and web support Cucumber export.
- Fanny Web live demo: failure HUD with Retry/Continue, run summary,
  Pause/Stop bar, browser back in the runner, and Enter in Schedule
  (608a769).
- Fanny Web live demo: Field desk matches Flutter layout and Host
  catalog behavior (36ddb20), including the Dashboard nav icon.
- Website: shared Field desk visual identity (amber accent, warm neutrals,
  IBM Plex) across landing, /web/, compare, guides, and docs; product
  preview plus real JSON flow above the fold.
- Website: "Problems Fanny solves" on the landing and /web/, plus
  `doc/problems-fanny-solves.md` (synced to /docs/), covering recurring
  UI testing pain with honest Flutter/web coverage.
- Website: tighten hero layout (no left-column gap, capped JSON panel,
  no horizontal overflow on mobile, single theme toggle).
- Fanny Web live demo: Field desk bottom bar stays pinned to the bottom
  edge on iOS 26 Safari.
- Website: fix primary button contrast, missing spaces around links/code,
  and remove em dashes from marketing copy.
- Fanny Web live demo: the “Starting demo…” notice clears once the HUD
  mounts.
- Fanny Web live demo: runner matches Flutter (All flows / Automations),
  Host catalog loads published flows with local fallback, and
  `ui.screenshot` works so `guided_tour` passes.
- Fanny Web live demo: Field desk matches the Flutter demo look and
  navigation (amber theme, Roboto, icons, bottom bar/rail); All flows
  opens the runner.
- Fanny Web live demo: Field desk fills the viewport (no page intro);
  SEO stays in `<head>` plus a `<noscript>` description.
- Example Field desk flows are pinned to fannyflows/demo-flows `v1.0.0`;
  edit them there and bump `example/demo_flows.lock`.
- Fanny Web live demo is now Field desk, matching the Flutter demo (dark mode, Follow pace, same 22 flow catalogs).
- Fanny Web live demo: HUD menu opens upward and the bar stays visible in iPhone Safari.
- Fanny Web live demo: HUD now matches the Flutter one (compact bottom bar, Material icons).
- README points to fannyflows.dev docs and demos, and uses one clear
  Fanny Flows description.

## 1.10.2

### Changed

- Pubspec description and documentation URL point at Fanny Flows docs.
- Project is now presented as Fanny Flows; the package name stays `fanny`.
- Website now presents the project as Fanny Flows; the package still installs as `fanny`.
- Website clarifies Fanny Flows for Flutter versus Fanny Web, including
  Flutter Web.
- `fanny_mcp` no longer depends on fanny, so it installs as a plain Dart
  package.

### Added

- Comparison pages vs Maestro and Appium, and a Flutter end-to-end testing guide.
- Site page at `/web/` for Fanny Web (SEO, overview, and links to the live demo).

### Fixed

- Fanny Web live demo: HUD shows a Finished summary, keeps intro text clear
  on narrow screens, and ships search metadata (title, description,
  canonical, Open Graph / Twitter).
- Fanny Web live demo: Demo / Follow / Fast run paces (Flutter
  `UiFlowPace`), step captions, and a HUD pace selector.

## 1.10.1

### Fixed

- `ui.waitUntilGone` waits a short grace period before treating a missing
  match as already gone, so a step that races ahead of a new route's loader
  does not succeed on the first empty poll.
- Navigator idle waits after leave/reset use a timed frame poll instead of a
  bare `endOfFrame`, so a stalled frame callback cannot hang Demo / Follow
  launch on web.
- `fanny_ci` imports only the pure-Dart selector-repair helpers, so
  `dart run fanny:fanny_ci` compiles without pulling the Flutter UI barrel.
- `fanny_ci --quarantine` runs listed flows but does not fail the build
  when they fail or pass only after retry, matching the widget-test gate.
- Fanny Web live demo updated: HUD works on iOS Safari.

## 1.10.0

### Added

- Landing SEO foundation: deterministic-replay positioning, comparison and
  FAQ, JSON-LD, Open Graph, AI-crawler robots.txt, and `/llms.txt`.
- Publish the Fanny Web live demo at `/demo/web/` on fannyflows.dev (separate
  TypeScript library for non-Flutter web apps; Flutter demo stays at `/demo/`).
- Demo mode: tap the screen for a Stop demo pill, or use Android back;
  a short start hint explains the gesture.

### Fixed

- Demo mode: the HUD no longer flashes between flows.
- Landing device mockup shows either the demo GIF or the reduced-motion
  still, not both; hero JSON no longer forces horizontal scroll on narrow
  viewports.
- `timeoutSeconds` keeps fractional values (for example `0.2`) instead of
  truncating them to whole seconds.

### Changed

- Flow Format 1.0 spec documents runner semantics: `continueOnFail`,
  `require` / `when` order, stop/`alwaysRun`, visibility gates, `mutates`,
  fractional timeouts, and `ui.enterText` / `ui.screenshot` / `ui.swipe`.
- Redesign fannyflows.dev with a custom Astro landing page and matching
  Starlight docs/spec theming (Flow Format 1.0 / Apache 2.0 copy; flow
  examples include required step `name` fields).
- Clarify Flow Format 1.0 for web runtimes: seeded `$random` same-runtime
  determinism, `$today` / `$today.iso`, `notEmpty` trimming, non-null
  `equals` / `notEquals`, and web finder / action mapping.
- Docs and site polish: live demo links, Flow Format 1.0 naming, schema
  URLs, clearer MCP setup, docs at `/docs/`, and reduced-motion stills.

## 1.9.0

### Added

- Official docs and landing site at [fannyflows.dev](https://fannyflows.dev)
  (Astro Starlight), including the open flow-format schema at
  `/schema/1.0.json`.
- Occluded-tap check: before a pointer action, Fanny scrolls the target into
  view, hit-tests coverage, recentres under pinned bars / FABs, then waits for
  overlays (or fails naming the cover). Per-step `"force": true` or
  `UiFlowConfig.forcePointer` skips the check.
- Recording writes `"$vars.password"` for `obscureText` fields; seed via
  extract. `FannySecrets` masks secrets in reports, exports, and curl copies.
- Versioned flow format `1.0` in `spec/` (`"fannyFlow": "1.0"`, JSON Schema,
  behaviour spec, extensions, conformance fixtures).
- Finder `identifier` for `Semantics(identifier: …)`; recording and Inspect
  use it when present.
- Optional per-step app logs and uncaught errors (`captureAppLogs`,
  `failOnAppError`); secrets in those lines are masked.
- `fanny_mcp` outline diffs after the first screen; app text marked untrusted.
  Package example, public API dartdoc, and a CI format check.
- View results can export a step-by-step Markdown/HTML guide with screenshots.
- Seeded `$random.*` values (`uuid`, `email`, `int`, `digits`, `word`, `name`).
- Finders: `leftOf` / `rightOf`, `checked`, `selected`, and `textRegex`.
- `fanny_ci` / GitHub Action: `--exclude-tag`, named plans, `--history`,
  `--watch`.
- Claude Code plugin for the four repository skills.
- Gate / `fanny_ci` selector-repair JSON and patch export (`--repair-patch`,
  `--apply-repairs`, `--fail-on-repair`).
- `FannyCaptureHost` optional `boundaryKey` and `enabled` for release-safe
  PNG screenshots via `RepaintBoundary`.

### Changed

- Repository URLs point at `fannyflows/fanny`.
- Demo login keeps the Sign In form centered on wide viewports.

## 1.8.0

### Added

- Configurable flow catalog folders (`FannyAssets.setPrefixes` /
  `UiFlowConfig.configure(flowFolders:)`, optional pubspec `fanny: flows:`,
  and CLI / CI resolution when no path is given). Default remains
  `assets/dev_flows/`.
- Demo run pace: human typing, tap cues, dwell, lower-third narration,
  optional `caption`, `demoLoop`, and a clean screen while recording.
- `ui.screenshot` for named high-resolution captures; run-scoped
  `FannyNamedScreenshots` with Export → Screenshots.
- `fanny_ci` CLI for live device runs over the VM Service, plus a reusable
  GitHub Action (`ci-action/`) and CI recipes for GitLab, Azure, Codemagic,
  and Bitrise.
- Optional flow `tags` with `--tag` / `FANNY_GATE_TAGS` / `ext.fanny.runAll`
  filters; gate template options for shard, report export, quarantine, and
  fail-on-flaky; consolidated batch JUnit with flaky markers.
- Recording export: `ext.fanny.step` calls are captured while recording runs;
  `ext.fanny.recording action=export` returns a named, lint-checked catalog.

### Fixed

- Switching pace mid-run (Fast / Follow) no longer freezes the walkthrough.
- Time Machine records after-step screenshots in Follow and Fast (including
  `app.*` hooks); Demo stays capture-free.
- Selecting Demo pace clears a stuck HUD pause; Demo no longer freezes on
  Mobile Safari (overlay frame waits, step ceiling, Pages PWA cache shim).

### Changed

- README is a short intro; longer sections live under `doc/`. Leads with
  “Explore with AI. Replay without it.” Demo GIF covers the full Guided tour.
- Watch Fanny work: Start demo is primary; All flows opens the panel without
  launching Run all.

### Docs

- Production access gating and one-set-of-flows four uses in the README.

## 1.7.0

### Added

- Ghost finger and live step captions in Follow pace.
- Watch Fanny work one-tap Run all launcher on Field desk.
- Break the app failure-lab launcher on Field desk.
- Finder Inspector in the HUD (Tools → Inspect finders).
- One-tap selector repair apply and rerun in the HUD.
- Accessibility X-Ray (`ui.auditA11y` + HUD overlay).
- Execution Time Machine with `FannyCaptureHost` for release-safe frames.
- HUD Tools panel (Inspect, X-Ray, Pace, Ghost finger).
- `fanny_mcp` companion for driving a live app over MCP.
- Deterministic `selectorRepair` suggestions on missed finders.

### Changed

- Compact HUD action bar; Tools holds Inspect, X-Ray, Pace, and Ghost finger.
- Time Machine opens from View results (header button or step row).
- Ghost finger Off/On control in the Tools panel.
- Field desk login leads with Watch Fanny work.
- Fanny chrome follows platform light/dark via `FannyPalette`.

### Docs

- Docs aligned with HUD Tools, overlays, Time Machine, and example flows.
- README stills under `doc/images/` and refreshed `doc/fanny_demo.gif`.

## 1.6.0

- **A step can say how long it may take.** `"timeoutSeconds": 20` on a step,
  or `UiFlowConfig.stepTimeout` for every step in the app, so a host handler
  that never returns is reported as a failed step instead of wedging the
  flow, the HUD, the batch and the gate. Nothing has a deadline until you set
  one; `ui.confirm` and `ui.ask` wait for a person and never get one.
- **Four more things `require` and `expect` can check:** `notEquals`, `max`,
  `oneOf` (a list of accepted values) and `matches` (a regular expression).
  A pattern Dart cannot read fails the rule and says so, and `fanny_lint`
  reports it as `invalid-regex` before anything runs.
- **Your own actions can say what they take.**
  `FlowHandlerRegistry.register('app.http', handler, spec: FannyActionSpec(…))`
  gives an `app.*` action a description, its required and optional params and
  the keys it returns. The linter then reports a step that leaves a required
  one out as `missing-param`, the same as for a `ui.*` step, and
  `ext.fanny.ping` answers with `actionSpecs` so a tool stops guessing.
  Entirely optional: a `register` without a spec behaves exactly as before.
- **One `$token` syntax, everywhere.** A token resolves wherever it is
  written, not only when it is the whole value: `"user-$vars.id@example.com"`
  and `"Due $today.day"` used to stay literal text. A path now reads inside
  the value — `$vars.user.name`, `$steps[0].items[2].id` — and a string that
  is one token keeps the value's type, so a lone `$params.count` reaches a
  handler as a number where it used to arrive as `"3"`. Those last two are
  what to check if a flow leaned on the old behaviour. A token nothing wrote
  now fails naming the token, the step it was written in, and what *is*
  available.
- **New lint rule `require-path-token`.** A `require` path has to be one
  whole token, `$vars.x` or `$steps[N].y`; a plain path was compared as its
  own text, so `{"path": "status", "contains": "s"}` passed for the wrong
  reason. The linter now says so, and at run time such a rule fails instead
  of passing. (`expect` is the one that takes a plain path into the step's
  result.)
- **One Fanny, everywhere.** Fanny's own chrome is fixed: the same light
  panel, HUD and dialog in every app it is opened in. **Removed:**
  `FannyTheme` (use `FannyPalette`), its fifteen color overrides and
  `apply()`, the dark `terminal` preset with `setPreset` / `presetNotifier` /
  `FannyThemeBuilder`, and the `dialogBuilder` hook with `FannyDialogSpec` —
  a host calling any of them will not compile. Your dialog still matters to a
  flow as a *target*: register it with `UiDriver.registerWidgetType` and add
  it to `UiDriver.dialogTypeNames`, which is what `ui.confirmDialog` names.
- **Run the whole catalog from outside the app.** `ext.fanny.runAll` starts
  the same set the HUD's **Run All** button runs, or the ids you name with
  `only=a,b,c`, and `ext.fanny.report` with `format=batch` says how far in it
  is and what has failed so far — while it runs.
- **One command writes your CI gate.** `dart run fanny:fanny_gate --install`
  writes the widget test that makes your flows fail the build, into your own
  `test/` folder, with the five things a widget test gets wrong by default
  already handled.
- **A flow says where it came from.** Flows the host handed over through
  `FannyAssets.extraCatalog` carry a chip in the list, and opening a flow
  names its origin under the title. Name the chip with
  `FannyAssets.extraCatalogLabel` — `Remote` for a catalog fetched from a URL.
- **Collect a run that failed.** `ext.fanny.report` reads the run the HUD is
  showing, so a script can pull the failure in front of it; poll its `status`,
  then `ext.fanny.close` to take the HUD down and start the next flow.
- `fanny_lint --served <dir>` lints the catalogs you host next to the ones you
  bundle, in one run.
- New docs:
  [Flows from a URL](https://github.com/fannyflows/fanny/blob/main/doc/host-hooks.md#flows-from-a-url),
  with a catalog this repo hosts on GitHub; the skills know the gate, hosted
  catalogs and `close`.

## 1.5.0

- `UiFlowConfig.captureFailureScreenshots`, so a failed step can report itself
  where no one is looking. A failure captures a PNG, and capturing a frame
  never completes under a widget test's fake clock, so under `flutter test`
  the failing step hung until the harness timeout instead of naming itself.
  True by default; a gate sets it false and still gets the finder, the
  candidates and the screen outline.
- A Cucumber report carries the calls each step made, as a plain-text
  attachment per step, wherever `FlowTraffic.capture` is wired. They lived in
  the HUD only, which is the one place the report exists to replace.
- An exported report is signed with the version that produced it. It had said
  1.1.0 since 1.1.0.
- `FlowCatalogLoader` is exported, so something other than the runner page can
  load the catalog — a test that runs the flows needed a `src/` import.
- New page:
  [Run your flows in CI](https://github.com/fannyflows/fanny/blob/main/doc/ci-gate.md):
  a widget test drives your catalog under `flutter test` and fails the build on
  a failed step, with no new API and no device. `doc/host-hooks.md` now
  documents `FlowTraffic.capture` as the hook it is, including that a recorded
  command carries the request's headers, authorization token included.

## 1.4.0

Driving `ext.fanny.*` against the running example for the first time found
five bugs the unit tests could not reach, four of them on the two paths that
need a live widget tree.

- `run` and `recording start` reach the Overlay again. The context Fanny finds
  by walking the tree *is* the Overlay, and `Overlay.of` only looks at
  ancestors, so every launch from the service threw "No Overlay widget found".
- `started: true` now means started. Both answered it without waiting for the
  launch, so a failure a microtask later was reported as a success the caller
  then polled for forever.
- The catalog loads for a caller who never opened Fanny. It was loaded by the
  runner page, so `run` answered "No flow" with the whole asset folder unread;
  `FlowCatalogLoader` is now shared by the page and the service.
- `ext.fanny.recording` with `action=stop` stops even when the clipboard
  refuses the copy, which a browser tab without focus does. It used to leave
  the recording armed and every later run answering "Fanny is recording". The
  chip keeps its retry: `UiFlowLauncher.stopRecording(copyToClipboard: false)`
  is the new way to end a session without the clipboard.
- `step` says when the finder was written next to `action` instead of inside
  `params`, instead of waiting fifteen seconds for an unspecified target.
- `tool/service_smoke.dart` drives the whole surface against a running app,
  with no package dependency.
- The example opens on the flows. **Automations** is the first thing in the
  sign-in panel instead of a ghost icon beside the heading, and the README
  says what the buttons are actually called: **Automations**, then **Run All**
  or a flow and **Run**.
- Every link in the README and the changelog is absolute. pub.dev drops a
  relative markdown link instead of resolving it, so the whole Documentation
  table read as plain words on the package page while it worked on GitHub. A
  test now keeps those two files absolute and still checks each target
  exists.
- The docs no longer claim a web build has no VM Service. That is true of a
  compiled build served as files; under `flutter run -d chrome` the debug
  compiler keeps the handlers and `ext.fanny.*` answers normally.

## 1.3.0

- `registerFannyServiceExtensions()` exposes `ext.fanny.*`, so a tool can read
  the screen, run one step or a whole flow, and collect the report over the
  Dart VM Service. It registers in every build mode; the host decides by
  calling it.
- `dart run fanny:fanny_context` harvests the finders, widget types, `app.*`
  handlers and fragments out of the source — including a key the app passes
  through a wrapper's own parameter, which no grep finds.
- `dart run fanny:fanny_lint --json`, for a tool rather than a person.
- `FlowRecordArchive` keeps the last recording, and `ext.fanny.recording`
  drives **Record**.
- Two host hooks: `UiDriver.controlTest` and `UiDriver.dialogRouteTest`, for a
  design system or for the standalone `material_ui` / `cupertino_ui`.
- Three more skills — `fanny-setup`, `fanny-host-hooks`, `fanny-migrate` —
  which `dart run fanny:fanny_skill --install` now installs together.
- Fixed: a clipboard copy that threw used to lose the recorded catalog.
- The README is an overview; the detail moved into [`doc/`](https://github.com/fannyflows/fanny/tree/main/doc).

## 1.2.0

- **`dart run fanny:fanny_lint` checks a catalog without starting the
  app.** Until now a bad flow only told you so at run time, and each
  attempt cost a restart: an unregistered action surfaced when the catalog
  loaded, an unknown `flowId` and a missing param only when the step ran,
  and a finder that named nothing only in the HUD. The linter reports all
  of those up front, plus the ones nothing used to report at all — a
  `$vars` no step extracts, a `$params` the caller never passes, a
  `ui.runFlow` cycle, a duplicate id, and a `direction` or `button` typo
  that silently falls back to `down` or to the primary button. It exits
  non-zero, so it drops into CI next to `flutter test`. The same checks
  now run behind the HUD's **Paste**, which reports what it found instead
  of accepting the catalog quietly.
- **`skills/fanny-flow` writes a flow from the project.** A Claude Code
  skill that fills in the blanks the README prompt asks a person to paste
  by hand: it reads the app's `ValueKey`s (including the ones built from a
  variable, which a quote-anchored grep misses), `registerWidgetType`
  names, `app.*` handlers and hidden fragments out of the source, writes
  the catalog and runs the linter before handing it back. It also pushes
  the two things a recorded flow never has — an `expect` that asserts the
  result, and `mutates` / `excludeFromRunAll` so the flow is safe in
  **Run All** — and, after saying what it is about to change, offers to
  add a `ValueKey` a control is missing or the `app.*` setup handler the
  journey needs, rather than working around either in JSON.
- **`dart run fanny:fanny_skill --install`** installs that skill into
  `.claude/skills/`. It locates its own copy in the pub cache, so there is
  no path to look up; run it without `--install` to see what the skill
  does first.
- **[`doc/ai-flow-examples.md`](https://github.com/fannyflows/fanny/blob/main/doc/ai-flow-examples.md)** walks four
  journeys against the example app end to end: the ask in plain words, the
  harvest commands with their real output, the catalog that comes back,
  and the linter's verdict — including a step that misses, the HUD report
  that explains it, and the one param that fixes it. A test lints every
  catalog the doc shows, so the examples cannot rot.
- The README leads the AI section with the two routes side by side —
  Claude Code in one command, or the prompt in any chat — instead of
  mentioning the skill in a footnote after the prompt. The prompt itself
  is unchanged and still works with any model.
- `doc/ai-flow-prompt.md` is now the authoritative copy of that prompt.
  The README embedded it twice; a test keeps the README block, the skill's
  copy and the action list in step with `registerFannyUiHandlers`, so the
  prompt can no longer tell a model about actions Fanny does not have.
- The schema documents 15 params the runner already honoured —
  `fromKey`, `toKey`, `placement`, `direction`, `dialogType`,
  `primaryType`, `secondaryType`, `button`, `thanKey`, `flowId`,
  `holdMs`, `settleMs`, `textIndex`, `scopeType` and
  `ignoreWhileLoading` — so editors autocomplete the params that are
  easiest to get wrong.
- `FlowHandlerRegistry.registeredActions` exposes the registered action
  names, and `fannyUiActions` names them as data for tooling.

## 1.1.0

- **Back to app** leaves Fanny without copying anything. **Copy screen
  outline** still copies the host screen's keys, text, and labels. Neither
  action requires resetting a finished run.
- **Cucumber Messages export.** `FlowCucumberReport.forRun` / `.forBatch`
  render a run as Cucumber Messages NDJSON, with the `before` and `after`
  PNGs of failed and blocked steps attached. Feed the file to the Cucumber
  HTML Formatter to see the screen that actually appeared, without the
  device. The clipboard reports are unchanged and still carry no payloads.
- The example includes a manual flow that fails on purpose to demonstrate
  before/after screenshots and Cucumber export.
- **The run outlives the HUD.** `FlowRunArchive` keeps the last run (or
  Run All batch) whichever way the HUD was dismissed. **Close** used to
  tear down the overlay and take the run with it, which put the reports
  out of reach exactly when someone wanted them; Fanny flow now re-opens
  the archived run instead. Only the latest run is kept, screenshots
  included — call `FlowRunArchive.clear()` to drop it.
- The Fanny flow execution header gained **JUnit** and **Cucumber** links
  beside the existing Copy and cURL ones, so the exports live on a surface
  that persists rather than only on the HUD. It also exposes the JSON run
  report.
- **Export Cucumber (N)** exports flows with results in the current
  filtered list. The **Run All** summary exports just that batch.
- Fixed a Flutter Web report crash caused by unstable flow hashes when
  steps contained map values.
- Flow selection keeps its tap feedback, and runner actions and result
  counts wrap instead of overflowing in narrow panes.
- The example registers `exportRunFile` (`example/lib/export/`): a browser
  download on web, a temp file elsewhere, behind a conditional import so
  the web demo still builds.
- New optional host hook `UiFlowConfig.exportRunFile(fileName, bytes)`.
  Fanny builds the bytes and never touches the file system, so the package
  stays dependency-free; the host writes, shares or uploads. Cucumber
  export in Fanny flow and the Run All summary appears only when the hook
  is registered.
- The HUD is focused on execution controls and **View results**; report
  copying and Cucumber export are available from the persistent Fanny flow
  results panel instead.

## 1.0.1

- README / pub.dev banner refreshed (phone HUD, flow JSON, cURL).

## 1.0.0

First stable release. The public API (`FlowRunnerPage`, `UiDriver` host
hooks, `UiFlowConfig`, `FannyAssets`, the JSON catalog schema) is what
we run in production and is now covered by semver: breaking changes wait
for 2.0.0.

- Example reborn as a multi-screen **Field desk**: responsive shell
  (rail / bottom bar), dashboard, board, job detail, schedule, inbox,
  settings, and its own design system (`AppButton`, `AppCard`,
  `AppDialog`, `AppLoader`, …).
- The example now wires every host hook: `registerWidgetType` per button
  variant, `buttonTapResolver`, `enabledTest`, `loaderTest`,
  `iconResolver`, `UiTextResolver.lookup` (en / es),
  `FannyTheme.apply(dialogBuilder:)`, `FannyAssets.extraCatalog` and
  `UiFlowConfig.resetToHome`.
- Eleven new flows cover `repeat` (times / whileVisible), `retry`,
  `continueOnFail`, `alwaysRun`, `when.skipGroup`, `ui.auditScreen`,
  `ui.swipe`, finders by `icon` / `l10n` / `label` / `below` /
  `enabled`, and `$today` / `$timestamp` / `$steps[n]`.
- Settings ships an **automation lab** (broken layout, flaky sync,
  offline, host catalog) so failure paths are reproducible on demand.
- Schema: `$schema` is accepted at the catalog root (the README asked
  for a line the schema rejected), plus `l10n` and `failOnError`.
- `ui.readText` and `ui.enterText` now resolve `l10n` keys like every other
  finder-taking action. `ui.readText {"l10n": ...}` used to wait on an empty
  finder and time out with `(unspecified)`.
- Visibility: a hit that lands on an **ancestor** of the target is no longer
  reported as `covered`. A large box whose content is centered (an empty
  state, a card) could fail `visible: true` when the HUD happened to sit
  over the centre probe point.
- Example: the `add_job` fragment drags with
  `repeat.whileVisible {key, withinKey: laneOpen}`, so a long-press the
  browser swallows is retried instead of leaving the next step to fail.
- The example opens in dark mode, and its app-bar action is now
  **Run automations** (**Automations** on phone widths). `theme_tour`
  sets light mode first, so tapping `darkModeSwitch` still turns dark
  *on* whatever the app state, and its cleanup restores the dark default.
- README: Quick start rewritten as five concrete integration steps for an
  app you already have (register handlers, declare the asset folder, push
  `FlowRunnerPage`, key the widgets, first flow) with a "what to wire
  next" table, and `dependencies` vs `dev_dependencies` spelled out.
  **Write a flow with a model** is now **Write a flow with an AI model**,
  with the two-minute loop spelled out and the models it works with named
  (any chat: Claude, ChatGPT, Gemini, Grok, Copilot, local).
  **Why Fanny** rewritten, plus **At a glance** with a table of contents,
  **What it does not do**, **Versioning and support**, and a
  [CONTRIBUTING.md](https://github.com/fannyflows/fanny/blob/main/CONTRIBUTING.md).
- Example: the dashboard metric row forced an infinite height inside the
  scroll view (`CrossAxisAlignment.stretch` with no bounded height); it is
  wrapped in `IntrinsicHeight` now. `example/test/` covers the shell
  layout at both widths.

## 0.5.43

- `when.platform` (`ios` / `android` / `web`, …) to skip steps off-target.
- Step `expect` can assert on captured `curl` / `curlCommands`.
- `ui.assertAbove`: fail unless one key is drawn above another.
- Drop `flutter_localizations`; HUD stays English via SDK defaults.
- HUD drag clamps to the overlay box; an expanded panel no longer
  blocks moving the control bar to the top.

## 0.5.42

- Sober Field desk and Fanny chrome: flat surfaces, no icons, slate
  primary.
- Example **Find job**: the search field filters Open so Pump drops out
  and Boiler stays.
- Drag into Done accepts the drop: opaque hit targets and a longer hold.
- Demo GIF refreshed; README cache-bust is `?v=0.5.42`.

## 0.5.41

- Example **Field desk**: login (empty / wrong / success), Open/Done
  job board, Site contacts; flows `finish_job`, `login_*`, `add_job`.
- Demo GIF and README cache-bust updated for Field desk.
- Live HUD no longer shows a screenshot filmstrip; step PNGs remain in
  the finished step / failure detail (with Screen outline on failures).
- Synthetic `ui.drag` passes pointers through the HUD so drops land on
  the app under an expanded Follow panel.
- Run All / Run failed follow the same top-to-bottom order as the list
  (domains A–Z).
- Session **Paste** catalog, **Screen** outline copy, and host
  `FannyAssets.extraCatalog` merge (Host badge).

## 0.5.40

- README **Why Fanny**: who runs a flow, Flutter SDK as the only
  dependency, and production use across 30 countries.
- `ui.confirm` / `ui.ask` human prompts; example **Ask for note**.

## 0.5.39

- README: **Write a flow with a model** — why AI authoring is the
  convenient path, a copy-paste prompt with Fanny rules, a filled
  example for the demo setlist, and a four-point human check.
- Record is framed as the tap-through alternative.

## 0.5.38

- In-app recorder: **Record** on the flow list captures taps, long
  press, double tap, swipe, and typing into Fanny flow JSON.
- Stop copies a validated catalog to the clipboard; the chip stays if
  copy fails.
- README section **Record a flow**.

## 0.5.37

- JSON Schema for flow catalogs (`schema/fanny-flow.schema.json`).
- Finder param `label` matches `Semantics.label` (or tooltip).
- HUD can copy a JUnit XML report of the current run.
- README covers filmstrip evidence, `expect` / `require`, and `$schema`.

## 0.5.36

- Bust pub.dev image CDN cache for the README banner URL.

## 0.5.35

- README / pub.dev banner refreshed (Flutter focus mark).

## 0.5.34

- Banner matches Fanny cream/brass styling; icon floats without
  a dark square plate. Mark is transparent for the same cutout.

## 0.5.33

- README banner (mark and Fanny) and pub.dev
  screenshots.
- Static analysis clean: null-aware `when`/`repeat`, Matrix4 APIs,
  BuildContext after batch runs.

## 0.5.32

- README mark and demo GIF use absolute URLs so pub.dev renders them.

## 0.5.31

- `ui.tap` with the same `text` just written by `ui.enterText` skips
  that field and uses another match.
- `ui.drag` accepts `placement`: `before`, `center`, or `after`.
  Omitted keeps the previous drop position.
- `ui.auditScreen` reports layout overflows on the current screen.
- README header with the package mark and pub.dev badges.

## 0.5.30

- HUD bar gives the flow name its own row (14px, two lines) and a
  full-height drag rail. Pace, pause, and stop sit on the next row and
  scroll sideways when they do not fit, so a narrow card does not
  overflow.

## 0.5.29

- Removes the Paper | Terminal switcher and its chrome bar from the
  flow runner. The host picks the preset with `FannyTheme.setPreset`
  (default remains paper).

## 0.5.28

- Hosts can set the live HUD surface opacity via
  `UiFlowConfig.configure(hudOpacity: …)` (0–1, default `0.62`).

## 0.5.27

- Optional `terminal` theme preset (Catppuccin Mocha, TUI chrome) beside
  the default `paper` look. Switch with Paper | Terminal in the runner;
  choice lasts for the session only.
- `FannyTheme` adds `surface`, `inset`, chrome tokens, and
  `FannyTheme.setPreset` / `presetNotifier` for live rebuilds.
- Console and HUD follow the active preset; host `apply` colors remain
  the paper snapshot.

## 0.5.26

- Flow list rows have a leading checkbox (on by default). Run All and
  Run failed only launch the checked flows, so a batch can skip ones
  the user unchecked. Manual flows stay off until filters narrow or
  the user checks them.

## 0.5.25

- `suspendOverlays` removes the HUD only when the scheduler is idle, or
  on the next post-frame callback (same rule as the highlight), so the
  entry is never torn down inside `InheritedElement.notifyClients`.

## 0.5.24

- `UiFlowLauncher.suspendOverlays` / `restoreOverlays` detach the HUD
  before a host locale rebuild and put it back afterward, so MaterialApp
  Localizations cannot assert on stale overlay dependents.

## 0.5.23

- HUD roots a full-screen `Stack` and anchors the chip with `Positioned`
  inside it, so the isolate shell above the entry cannot leave the HUD
  stuck at the top of the overlay.

## 0.5.22

- HUD `Positioned` stays a direct overlay child. `Localizations` (and its
  `Semantics`) sits inside the card, so the chip anchors to the bottom and
  no longer throws ParentData errors on each step.

## 0.5.21

- HUD overlays use a closed inherited shell (MediaQuery, selection,
  CupertinoTheme, fixed-`en` Localizations, Theme) and the nearest app
  Overlay so a host locale change cannot assert on MaterialApp.

## 0.5.15

- HUD keeps the position the user dragged it to across flow changes,
  batch runs, and highlight re-inserts.
- Demo GIF refreshed for the current setlist example.
- pub.dev topics aligned with UI-test discovery (`testing`, `ui-test`,
  `e2e`, `integration-test`, `automation`).

## 0.5.14

- Run All summary dialog is denser: no color stat cards, one verdict
  line with elapsed, and a compact list of every flow with layer,
  domain, step counts, duration, and failure detail.

## 0.5.13

- Example: `app.resetBoard` waits for frames and clears Setlist before
  refreshing Ideas, so the night flow no longer scrolls for Ember while
  it still sits in the setlist lane.

## 0.5.12

- HUD: translucent card (alpha 0.62), drag handle to move it, smaller
  on compact screens and collapsed by default on mobile. Still ignored
  by finders and hit-tests via `hudHitTestToken`.

## 0.5.11

- Example: no page scroll between lanes and publish; room dropdown;
  Door check-in flow; nested `ui.runFlow` / `when`; JSONPlaceholder
  session with per-step cURL via `FlowTraffic`.

## 0.5.10

- Timeout with `withinKey` / `withinType` and zero matches lists up to 8
  keys and texts under that parent, or `scope missing` when the parent is
  gone.
- Visible text matching normalizes NBSP and zero-width space (`exactText`
  stays literal).
- Timeout / hit reports prefer `registerWidgetType` names over minified
  `runtimeType` strings.
- Loading the catalog lists actions that are not in `FlowHandlerRegistry`
  (including nested `ui.runFlow`) before Run.

## 0.5.9

- Fix: the Run All summary (elapsed time and pass/fail) shows after UI
  flows. Portal pops Fanny before the run, so the old page context was
  already unmounted and the dialog was dropped. A single finished UI flow
  uses the same summary.

## 0.5.8

- Fix: a control under the expanded HUD stays visible to `ui.waitFor` and
  `ui.tap`. The hit path's Positioned and Overlay ancestors were counted as
  a cover, so Liberar-style buttons timed out as `covered`.

## 0.5.7

- Fix: `ui.scrollUntilVisible` with `withinKey` nudges the innermost
  scrollable under that key (nested lists). Clearer error when the target
  exists outside the scope.
- Example: `app.resetBoard` at the start of Build setlist so re-runs find
  Ember/Vinyl in Ideas again.

## 0.5.6

- Example: Network flow fetches a real HTTP catalog; UI flow scrolls a tall
  Ideas list, drags two tracks, publishes, and reads the Live label.
- Layer chip label: `mw` shows as **Network** (JSON layer id unchanged).

## 0.5.5

- Fix: `FlowRunnerPage` uses Fanny's light paper theme so a dark host
  `ThemeData` no longer washes out step nodes and canvas contrast.

## 0.5.4

- Example: dark setlist demo with drag, scroll, `$vars`, and Follow pace.
- `UiFlowConfig.resetPace` restores the pace from `configure` (demo stays
  slow across runs).

## 0.5.3

- Docs: live Flutter web demo on GitHub Pages
  ([fannyflows.dev](https://fannyflows.dev/)).

## 0.5.2

- Fix: Run All summary dialog shows again when a host `dialogBuilder` is set.
  Rich `body` widgets no longer go through the host builder (text confirms
  still do).

## 0.5.1

- Docs: README comparison vs other UI tools, richer `example/` (save-profile
  UI flow + `app.stamp`), and a demo GIF.

## 0.5.0

- Removed `flutter_bloc`. `FlowRunnerCubit` is now a `ChangeNotifier` with the
  same `state`, `runFlow`, and `close` API. Host apps no longer need bloc to
  depend on Fanny.

## 0.4.0

- Host theming: set `FannyTheme` colors and an optional `dialogBuilder` so
  confirmation dialogs can use the app design system (defaults unchanged).

## 0.3.0

- Removed `freezed_annotation`. Flow models and runner state are hand-written
  with the same constructors and `copyWith` API.

## 0.2.0

- Removed the `dropdown_button2` dependency. Host apps that drive that widget
  must set `UiDriver.dropdownButtonTest` (and may still register the type with
  `registerWidgetType`).
- Documented `ui.*` actions, parameter interpolation, and host hooks in the
  README. Added library and public-API dartdoc.

## 0.1.1

- Relative date params: `$today+2d`, `$today-1d.day`, `$today.year`, and
  `$today.iso` resolve when interpolating step parameters.

## 0.1.0

- Initial release of the in-app JSON flow runner.
