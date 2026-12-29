<!-- Linked from README.md. -->

# Why Fanny

**The problem was never writing the tests. It was keeping them.** We tried the
usual routes — `integration_test`, Patrol, external runners — and on paper
they worked. Then the app moved, as apps do. Every redesign broke a round of
finders, and fixing them meant a developer, a test project and a build. With
no dedicated automation engineer, that bill comes due every sprint until the
suite quietly stops being run. A suite nobody runs is worse than no suite:
it still costs, and it protects nothing.

So we moved the flows inside the app:

- **A flow is a JSON file**, not code. A changed key is a one-line edit, on
  the flow that broke, by whoever found it — no Dart, no test target to
  rebuild. It reaches the app with the next build, or straight away if the
  catalog is served from a URL or pasted into the HUD.
- **Anyone with the build can run one.** QA on a phone, a PM checking a
  release candidate, a support engineer reproducing a ticket — a HUD inside
  the app, not a command line.
- **The flows can live on a server.** Point Fanny at a URL and the catalog is
  fixable without shipping a release at all, bundled and remote flows side by
  side in the same list.
- **Nothing to install, anywhere.** One dependency, the Flutter SDK. No CLI on
  every machine, no second project, no code generation, no native setup.
- **And the same flows gate the build.** A widget test drives the catalog
  under `flutter test`, on an ordinary runner, and exits non-zero on a failed
  step. The example's 18 flows take about ten seconds.
  [Run your flows in CI](ci-gate.md).

When a step does fail, Fanny says which finder missed, what it saw instead,
and what was on screen — and exports the run as a
[Cucumber report with screenshots](reports.md)
that a developer can read without the device it failed on.

**We are not claiming this replaces a device farm.** Fanny drives the widget
tree, so platform channels, permission dialogs and native views are out of
reach — see [What it does not do](../README.md#what-it-does-not-do). What
it replaces is the cost of owning a suite: the part where you need a flow
today, from the screen in front of you, and need it to still work next month.

| | Fanny | `integration_test` / Patrol | Maestro |
| --- | --- | --- | --- |
| Where it runs | Inside the app, same isolate, live widget tree | Test isolate, driven from a test target | Outside the app, driving the device |
| How a flow is written | JSON — by hand, from a model, or recorded in-app; bundled with the app or fetched from a URL | Dart test code | YAML flows |
| Who can run one | Anyone with the build: dev, QA, PM, release manager — and `flutter test` in CI | CI, and whoever runs the suite locally | CI, or someone with the CLI |
| Your design system | Host hooks teach it your components (`registerWidgetType`, dialog builder, …) | Finders written in the test | Accessibility / view IDs |
| UI + app/API steps | One flow does both: tap through a screen, then call your own code or API in the next step, passing values along | Separate layers | UI-focused |
| When a step fails | The HUD names the finder that missed, the candidates it saw, and the screen outline | Stack trace and logs | Logs, screenshots, video |
| When the UI changes | Edit one step in a JSON file — the person who found it can fix it | Fix finders in Dart, rebuild the test target | Edit the YAML, re-run the CLI |
| What you add to the project | One dependency and a folder of JSON | A test target, a driver, and the tool's native setup | A CLI on every machine and in CI |
| Where it fits | Authoring, iteration, repro, a smoke run from a debug menu, the same flows as a `flutter test` gate | Gated CI regression on a device | Black-box E2E, multi-app journeys |

All three are worth having. Fanny is the one whose upkeep is a JSON edit
rather than a Dart change, which is why ours is the suite still being run. The
product is **Fanny Flows**; the Dart package on pub.dev stays `fanny`. Both
are named after Fanny, our team's QA lead.
