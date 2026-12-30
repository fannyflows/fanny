# Common UI testing problems and how Fanny handles them

Teams have hit the same UI testing pain for years: brittle selectors, flaky
waits, heavy setup, opaque failures, costly AI-at-runtime agents, and demos
that rot when the UI changes. This page maps those problems to what Fanny
Flows does today.

**Coverage labels**

- **Flutter:** the `fanny` package and optional `fanny_mcp` on every Flutter
  platform (Android, iOS, web, macOS, Windows, Linux).
- **Web:** Fanny Web (`@fannyflows/web`) for apps that are *not* built with Flutter.
  Install from GitHub today; npm package coming soon. Playwright runs the same
  flows in CI.
- **Both:** Flow Format 1.0 and the same ideas on both sides.

Honest limits are listed at the end.

## Tests break whenever the UI changes

A renamed widget or shuffled layout breaks locators. Teams spend hours
patching tests that still describe the same journey.

**How Fanny handles it (both):** flows prefer stable keys (`key`,
`identifier`) and readable finders. A key rename is usually a one-line JSON
edit. When a finder misses, Fanny suggests a deterministic selector repair
you review and approve. It never silently "heals" a step.

```json
{
  "id": "tap_done",
  "action": "ui.tap",
  "params": { "key": "doneButton" }
}
```

Docs: [Selector repair](selector-repair.md), [Why Fanny Flows](why-fanny.md),
[Recording](recording.md).

## Flaky tests

Passes and failures flip with timing, animation, or shared state, so CI
becomes noise.

**How Fanny handles it (Flutter; web waits and paces):** use explicit waits
(`ui.waitFor`, `ui.waitUntilGone`). Step `retry` marks a step `flaky` instead
of hiding the failure. CI can keep history, fail on flaky, and quarantine
noisy flows.

```json
{
  "id": "wait_board",
  "action": "ui.waitFor",
  "params": { "key": "laneOpen", "timeoutSeconds": 15 }
}
```

Docs: [CI gate](ci-gate.md), [CI recipes](ci-recipes.md),
[Flow reference](reference.md).

## Setup and CI pain

Drivers, separate test projects, and brittle native setup keep E2E from
landing in everyday CI.

**How Fanny handles it (Flutter):** one dependency (`flutter pub add fanny`),
no second project. `fanny_gate --install` writes the CI test.

**Web (partial):** Fanny Web installs from the GitHub repo today (not on npm
yet). Pair it with Playwright you already use: `runFannyFlow` from
`@fannyflows/web/playwright`.

```bash
flutter pub add fanny
dart run fanny_gate --install
```

Docs: [Quick start](quickstart.md), [CI gate](ci-gate.md),
[Fanny Web overview](https://fannyflows.dev/web/).

## Slow feedback when a test fails

A red CI job without a clear screen or step leaves QA and engineering guessing.

**How Fanny handles it (Flutter):** reports (JSON, JUnit, Cucumber) include
before/after screenshots, Time Machine, and the finder that missed.

**Web (partial):** JSON and JUnit from the in-app runner and the Playwright
adapter, plus Cucumber Messages NDJSON from the in-app runner (**Export
Cucumber** in the Run All summary) or the `toCucumberReport` SDK function.
Time Machine is Flutter-first.

Docs: [Reports](reports.md), [Time Machine](time-machine.md),
[HUD](hud.md).

## Non-coders in QA struggle to author tests

Manual QA wants to automate without learning a full language. Pure no-code
tools often stall on maintenance and debugging.

**How Fanny handles it (both, partial):** readable JSON, in-app recording,
finder inspector, and a HUD anyone with the build can open. Engineering still
needs to ship stable keys and the Fanny dependency.

Docs: [Recording](recording.md), [Finder inspector](finder-inspector.md),
[HUD](hud.md).

## AI agents are costly and non-deterministic at run time

Prompt-driven runs burn tokens every execution and can take a different path
tomorrow.

**How Fanny handles it (both):** AI helps *create* flows (Flutter via
`fanny_mcp`; web via `@fannyflows/mcp` / `@fannyflows/web/mcp-bridge`). Replay is the saved JSON:
deterministic, no model on the path, no per-step cost.

Docs: [MCP server](mcp.md), [Write flows with AI](write-flows-with-ai.md),
[Demo mode](demo-mode.md).

## Demos and product tours go stale

Recorded videos and click-through captures drift as soon as the UI ships a
change.

**How Fanny handles it (both):** Demo pace replays the same QA JSON flows
inside the real app (human typing, visible taps, narration). If a step breaks,
the run fails like a test, so the demo stays honest.

Docs: [Demo mode](demo-mode.md),
[vs interactive demo tools](https://fannyflows.dev/compare/demo-tools/).

## Honest limits

- **Native OS UI (Flutter):** permission dialogs, notifications, biometrics,
  and other views outside the Flutter tree are out of scope. Pair Fanny with
  a native driver when you need that layer.
- **Visual regression:** Fanny captures screenshots and Time Machine frames.
  It does not diff pixels for you.
- **Fanny Web packaging:** install from GitHub; npm publish is not available
  yet.
- **Cross-app journeys:** one Flow Format across Flutter and non-Flutter web,
  but a single flow does not jump between two separate apps.

See also [Why Fanny Flows](why-fanny.md) and the
[Flutter E2E guide](https://fannyflows.dev/guides/flutter-e2e-testing/).
