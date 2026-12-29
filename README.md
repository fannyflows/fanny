# Fanny Flows

<p align="center">
  <a href="https://github.com/fannyflows/fanny">
    <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/fanny-banner.jpg?v=1.10.2" alt="Fanny Flows" />
  </a>
</p>

<p align="center">
  <strong>Fanny Flows: create Flutter UI tests with AI, then replay them as deterministic JSON. Fast, free and open source, for dev and QA teams.</strong>
</p>

<p align="center">
  The <code>fanny</code> package on
  <a href="https://pub.dev/packages/fanny">pub.dev</a>.
  Works on every Flutter platform, including Flutter Web.
  For web apps <em>not</em> built with Flutter, use the separate
  <a href="https://github.com/fannyflows/fanny-web">Fanny Web</a> library
  (<a href="https://fannyflows.dev/web/">fannyflows.dev/web</a>).
</p>

<p align="center">
  <a href="https://fannyflows.dev/">Website</a>
  ·
  <a href="https://fannyflows.dev/docs/">Docs</a>
  ·
  <a href="https://fannyflows.dev/demo/">Flutter demo</a>
  ·
  <a href="https://fannyflows.dev/demo/web/">Web demo</a>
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

> We run Fanny in production on our own Flutter apps — iOS, Android and Web,
> 30 countries, several languages. We wrote it because every other route we
> tried cost more to maintain than it ever saved us.

| 🧪 Test | 🎬 Demo | ✨ AI |
| --- | --- | --- |
| QA runs flows in the in-app HUD; the same JSON gates [CI](https://fannyflows.dev/docs/ci-gate/). | Play polished walkthroughs with [Demo mode](https://fannyflows.dev/docs/demo-mode/). | An agent [explores](https://fannyflows.dev/docs/mcp/) → you [review](https://fannyflows.dev/docs/recording/) the JSON → HUD and CI [replay](https://fannyflows.dev/docs/ci-gate/) with no model. |

## Quick start

Three steps. Full detail (keys, assets, production gating) is in the
[quick start](https://fannyflows.dev/docs/quickstart/).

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
[a report with screenshots](https://fannyflows.dev/docs/reports/),
not a stack trace.

## Go further

| Topic | |
| --- | --- |
| [Why Fanny](https://fannyflows.dev/docs/why-fanny/) | Why flows live in the app as JSON |
| [Write flows with AI](https://fannyflows.dev/docs/write-flows-with-ai/) | Skills, [chat prompt](https://fannyflows.dev/docs/ai-flow-prompt/), [examples](https://fannyflows.dev/docs/ai-flow-examples/), MCP |
| [Claude Code plugin](https://fannyflows.dev/docs/claude-code-plugin/) | Install the four skills with `/plugin marketplace add fannyflows/fanny` |
| [AI agents over MCP](https://fannyflows.dev/docs/mcp/) | Explore with [`fanny_mcp`](https://github.com/fannyflows/fanny/tree/main/packages/fanny_mcp); later steps return an [outline diff](https://github.com/fannyflows/fanny/blob/main/packages/fanny_mcp/README.md#outline-diff), and app text is marked untrusted |
| [Service extensions](https://fannyflows.dev/docs/service-extensions/) | Live `ext.fanny.*` surface an agent can drive |
| [CI](https://fannyflows.dev/docs/ci-gate/) | Same flows under `flutter test` or `fanny_ci` (`--exclude-tag`, `--plan`, `--history`, `--watch`); [recipes](https://fannyflows.dev/docs/ci-recipes/) (including [selector repairs](https://fannyflows.dev/docs/ci-recipes/#selector-repairs-in-ci)) |
| [Reports](https://fannyflows.dev/docs/reports/) | Cucumber HTML, step-by-step guides, screenshots, request curls, optional app logs |
| [Demo mode](https://fannyflows.dev/docs/demo-mode/) | Narrated walkthroughs for demos and onboarding |
| [HUD controls](https://fannyflows.dev/docs/hud/) | Tools, pace, ghost finger, results |
| [Flow folders](https://fannyflows.dev/docs/flow-folders/) | Where Fanny looks for catalogs |
| [Host hooks](https://fannyflows.dev/docs/host-hooks/) | Your design system, dialogs, loaders, remote catalogs |
| [Recording](https://fannyflows.dev/docs/recording/) | Tap through the app; export a flow (`$vars.password` for obscure fields) |
| [Secret masking](https://fannyflows.dev/docs/secrets/) | Keep passwords and tokens out of reports and exports |
| [Time Machine](https://fannyflows.dev/docs/time-machine/) | Before/after frames from View results; [release-safe PNGs](https://fannyflows.dev/docs/time-machine/#release-safe-frame-capture) via `FannyCaptureHost` / `RepaintBoundary` |
| [Named screenshots](https://fannyflows.dev/docs/named-screenshots/) | `ui.screenshot` for demo PNGs (same release-safe capture) |
| [Flow format](https://fannyflows.dev/spec/) | Portable `1.0` JSON contract, schema, conformance |
| [Flow reference](https://fannyflows.dev/docs/reference/) | Every `ui.*` action, finders (`identifier`, `label`, `textRegex`, `leftOf`, `checked`, …), `$random.*` values, occluded-tap check, lint rules |
| [Field desk](https://fannyflows.dev/docs/field-desk-demo/) | The example app and live demo entry points |
| [All docs](https://fannyflows.dev/docs/) | Full documentation index |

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
[flow format spec](https://fannyflows.dev/spec/).
Each release is tested against Flutter stable (minimum `3.32.0`). See the
[changelog](https://github.com/fannyflows/fanny/blob/main/CHANGELOG.md).

Found a bug?
[Open an issue](https://github.com/fannyflows/fanny/issues) — a failing step's
**Copy failure report** is usually enough. Pull requests welcome;
[CONTRIBUTING.md](https://github.com/fannyflows/fanny/blob/main/CONTRIBUTING.md).

## License

[Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0).
