# Fanny Flows

<p align="center">
  <a href="https://github.com/fannyflows/fanny">
    <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/fanny-banner.jpg?v=1.10.2" alt="Fanny Flows" />
  </a>
</p>

<p align="center">
  <strong>Explore with AI. Replay without it.</strong>
</p>

<p align="center">
  The <code>fanny</code> package on
  <a href="https://pub.dev/packages/fanny">pub.dev</a> — JSON UI flows that
  run inside your live Flutter app, for QA, demos and CI. An agent can write
  them by exploring the app; they replay as plain JSON with no model, no
  tokens and no per-run cost.
</p>

<p align="center">
  <a href="https://pub.dev/packages/fanny">
    <img src="https://img.shields.io/pub/v/fanny.svg" alt="pub package" />
  </a>
  <a href="https://github.com/fannyflows/fanny/actions/workflows/ci.yml">
    <img src="https://github.com/fannyflows/fanny/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <a href="https://github.com/fannyflows/fanny/tree/main/packages/fanny_mcp">
    <img src="https://img.shields.io/badge/MCP-fanny__mcp-6E56CF" alt="MCP server: fanny_mcp" />
  </a>
  <a href="https://www.apache.org/licenses/LICENSE-2.0">
    <img src="https://img.shields.io/badge/license-Apache%202.0-blue.svg" alt="license" />
  </a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/fanny_demo.gif?v=1.10.2" alt="Fanny Flows demo" width="360" />
</p>

<p align="center">
  <a href="https://fannyflows.dev/demo/"><strong>Try the live demo</strong></a>
</p>

> We run Fanny in production on our own Flutter apps — iOS, Android and Web,
> 30 countries, several languages. We wrote it because every other route we
> tried cost more to maintain than it ever saved us.

| 🧪 Test | 🎬 Demo | ✨ AI |
| --- | --- | --- |
| QA runs flows in the in-app HUD; the same JSON gates [CI](https://github.com/fannyflows/fanny/blob/main/doc/ci-gate.md). | Play polished walkthroughs with [Demo mode](https://github.com/fannyflows/fanny/blob/main/doc/demo-mode.md). | An agent [explores](https://github.com/fannyflows/fanny/blob/main/doc/mcp.md) → you [review](https://github.com/fannyflows/fanny/blob/main/doc/recording.md) the JSON → HUD and CI [replay](https://github.com/fannyflows/fanny/blob/main/doc/ci-gate.md) with no model. |

## Quick start

Three steps. Full detail (keys, assets, production gating) is in
[doc/quickstart.md](https://github.com/fannyflows/fanny/blob/main/doc/quickstart.md).

**1. Install**

```yaml
dependencies:
  fanny: ^1.10.2
```

**2. Add the runner**

```dart
import 'package:fanny/fanny.dart';

void main() {
  registerFannyUiHandlers(FlowHandlerRegistry.instance);
  runApp(const MyApp());
}

// From your debug menu:
Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => const FlowRunnerPage()),
);
```

**3. Write a flow** in `assets/dev_flows/` (list that folder under
`flutter: assets:` in `pubspec.yaml`):

```json
{
  "$schema": "https://fannyflows.dev/schema/1.0.json",
  "flows": [
    {
      "id": "sign_in",
      "name": "Sign in",
      "layer": "ui",
      "steps": [
        {
          "id": "email",
          "name": "Enter email",
          "action": "ui.enterText",
          "params": { "key": "emailField", "text": "ada@field.test" }
        },
        {
          "id": "submit",
          "name": "Tap sign in",
          "action": "ui.tap",
          "params": { "key": "signInButton" }
        },
        {
          "id": "landed",
          "name": "Home is visible",
          "action": "ui.waitFor",
          "params": { "key": "homeTitle", "visible": true }
        }
      ]
    }
  ]
}
```

Restart the app, open the runner, pick the flow, press **Run**.

## What a flow looks like

A flow is plain JSON. The HUD runs it against the **live** app — taps, text,
dialogs, waits — with no driver process and no second project.

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/flow-catalog.png?v=1.10.2" alt="Fanny flow catalog" width="280" />
</p>

When a step fails you get
[a report with screenshots](https://github.com/fannyflows/fanny/blob/main/doc/reports.md),
not a stack trace.

## Go further

| Topic | |
| --- | --- |
| [Why Fanny](https://github.com/fannyflows/fanny/blob/main/doc/why-fanny.md) | Why flows live in the app as JSON |
| [Write flows with AI](https://github.com/fannyflows/fanny/blob/main/doc/write-flows-with-ai.md) | Skills, [chat prompt](https://github.com/fannyflows/fanny/blob/main/doc/ai-flow-prompt.md), [examples](https://github.com/fannyflows/fanny/blob/main/doc/ai-flow-examples.md), MCP |
| [Claude Code plugin](https://github.com/fannyflows/fanny/blob/main/doc/claude-code-plugin.md) | Install the four skills with `/plugin marketplace add fannyflows/fanny` |
| [AI agents over MCP](https://github.com/fannyflows/fanny/blob/main/doc/mcp.md) | Explore with [`fanny_mcp`](https://github.com/fannyflows/fanny/tree/main/packages/fanny_mcp); later steps return an [outline diff](https://github.com/fannyflows/fanny/blob/main/packages/fanny_mcp/README.md#outline-diff), and app text is marked untrusted |
| [Service extensions](https://github.com/fannyflows/fanny/blob/main/doc/service-extensions.md) | Live `ext.fanny.*` surface an agent can drive |
| [CI](https://github.com/fannyflows/fanny/blob/main/doc/ci-gate.md) | Same flows under `flutter test` or `fanny_ci` (`--exclude-tag`, `--plan`, `--history`, `--watch`); [recipes](https://github.com/fannyflows/fanny/blob/main/doc/ci-recipes.md) (including [selector repairs](https://github.com/fannyflows/fanny/blob/main/doc/ci-recipes.md#selector-repairs-in-ci)) |
| [Reports](https://github.com/fannyflows/fanny/blob/main/doc/reports.md) | Cucumber HTML, step-by-step guides, screenshots, request curls, optional app logs |
| [Demo mode](https://github.com/fannyflows/fanny/blob/main/doc/demo-mode.md) | Narrated walkthroughs for demos and onboarding |
| [HUD controls](https://github.com/fannyflows/fanny/blob/main/doc/hud.md) | Tools, pace, ghost finger, results |
| [Flow folders](https://github.com/fannyflows/fanny/blob/main/doc/flow-folders.md) | Where Fanny looks for catalogs |
| [Host hooks](https://github.com/fannyflows/fanny/blob/main/doc/host-hooks.md) | Your design system, dialogs, loaders, remote catalogs |
| [Recording](https://github.com/fannyflows/fanny/blob/main/doc/recording.md) | Tap through the app; export a flow (`$vars.password` for obscure fields) |
| [Secret masking](https://github.com/fannyflows/fanny/blob/main/doc/secrets.md) | Keep passwords and tokens out of reports and exports |
| [Time Machine](https://github.com/fannyflows/fanny/blob/main/doc/time-machine.md) | Before/after frames from View results; [release-safe PNGs](https://github.com/fannyflows/fanny/blob/main/doc/time-machine.md#release-safe-frame-capture) via `FannyCaptureHost` / `RepaintBoundary` |
| [Named screenshots](https://github.com/fannyflows/fanny/blob/main/doc/named-screenshots.md) | `ui.screenshot` for demo PNGs (same release-safe capture) |
| [Flow format](https://github.com/fannyflows/fanny/blob/main/spec/README.md) | Portable `1.0` JSON contract, schema, conformance |
| [Flow reference](https://github.com/fannyflows/fanny/blob/main/doc/reference.md) | Every `ui.*` action, finders (`identifier`, `label`, `textRegex`, `leftOf`, `checked`, …), `$random.*` values, occluded-tap check, lint rules |
| [Field desk](https://github.com/fannyflows/fanny/blob/main/doc/field-desk-demo.md) | The example app and live demo entry points |
| [All docs](https://github.com/fannyflows/fanny/blob/main/doc/README.md) | Full documentation index |

## What it does not do

- **Anything outside the Flutter tree** — OS permission prompts, native share
  sheets, notifications, platform views (WebView, native maps).
- **More than one app** — no app switching or journeys that leave the build.
- **A device farm** — flows gate a build under `flutter test` and run on a real
  build, but Fanny does not provision devices or OS versions. Keep
  `integration_test`, Patrol or Maestro for that layer.

## Versioning and support

Fanny follows [semver](https://semver.org). From **1.0.0** the public API and
flow JSON format (`fannyFlow: "1.0"`) are stable — see the
[flow format spec](https://github.com/fannyflows/fanny/blob/main/spec/README.md).
Each release is tested against Flutter stable (minimum `3.32.0`). See the
[changelog](https://github.com/fannyflows/fanny/blob/main/CHANGELOG.md).

Found a bug?
[Open an issue](https://github.com/fannyflows/fanny/issues) — a failing step's
**Copy failure report** is usually enough. Pull requests welcome;
[CONTRIBUTING.md](https://github.com/fannyflows/fanny/blob/main/CONTRIBUTING.md).

## License

[Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0).
