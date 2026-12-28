<!-- Linked from README.md. The README keeps a short 3-step path; this is the full version. -->

# Quick start

Fanny is a tool you bolt onto an app you already have. Your widget tree does
not change: add the dependency, register the `ui.*` actions, drop a JSON file
in an asset folder, and push one page from your debug menu.

## Install

```yaml
dependencies:
  fanny: ^1.9.0
```

It belongs in `dependencies`, not `dev_dependencies`: the runner is a page of
your app, not a test. You can ship it in production builds — keep the runner
and HUD hidden from end users, and open access for your team behind a feature
flag (remote config, test accounts), a flavor, or a dev-only menu. Use
`kDebugMode` only when you want it in debug builds alone.

Nothing else to add: the only dependency is the Flutter SDK, and there is no
`flutter_bloc` and no code generation.

## 1. Register the UI actions

`registerFannyUiHandlers` teaches the registry every `ui.*` step
(`ui.tap`, `ui.enterText`, `ui.waitFor`, `ui.drag`, …). Call it once:

```dart
import 'package:fanny/fanny.dart';

void main() {
  registerFannyUiHandlers(FlowHandlerRegistry.instance);
  runApp(const MyApp());
}
```

## 2. Declare the catalog folder

Fanny reads every `*.json` under your flows folder (`assets/dev_flows/` by
default). Create the folder and list it in `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/dev_flows/
```

Other folders, package assets, and pubspec `fanny: flows:` —
see [Flow catalog folders](flow-folders.md).

## 3. Open the runner from your debug menu

`FlowRunnerPage` is an ordinary page — push it the way you push any other:

```dart
import 'package:flutter/foundation.dart' show kDebugMode;

// inside your debug menu's `children: [ ... ]`
if (kDebugMode)
  ListTile(
    title: const Text('Run automations'),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FlowRunnerPage()),
    ),
  ),
```

That is the whole integration. No wrapper around `MaterialApp`, no overlay
to insert, nothing left running when the page is closed. To start a flow,
Fanny pops its own page, floats a HUD over your live screens, drives them,
and pushes itself back when the run ends.

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/flow-catalog.png?v=1.9.0" alt="Fanny flow catalog" width="280" />
</p>

## 4. Key the widgets you want to drive

A step finds a widget by key, text, type, icon, or semantics label. Keys are
the stable choice: they survive copy changes and translations.

```dart
TextField(key: const ValueKey('emailField'), …)
FilledButton(key: const ValueKey('signInButton'), …)
```

You do not have to key everything up front — key the screen you are
automating now. With that screen in front of you, open Fanny and tap
**Copy screen outline**: it copies every key, text, and label currently on
it, ready to paste into a flow or into a model prompt. To leave Fanny without
copying, choose **Back to app**. Both actions remain available after a flow
finishes.

## 5. Write the first flow

Save this as `assets/dev_flows/smoke.json`:

```json
{
  "$schema": "https://raw.githubusercontent.com/fannyflows/fanny/main/schema/fanny-flow.schema.json",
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
          "id": "password",
          "name": "Enter password",
          "action": "ui.enterText",
          "params": { "key": "passwordField", "text": "field-note" }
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

Restart the app — a new asset file is picked up by a build, not by hot
reload — then open the runner, pick the flow and press **Run**. Switch the
pace to **Follow** to watch each step highlight before it fires.

That is the last flow you need to type by hand:
[write the next one with AI](write-flows-with-ai.md).

`layer: "ui"` marks a flow as one that drives the live tree, which is how
the list shows the **UI** badge and filter (Fanny also infers it from any
`ui.*` step, but say it explicitly). The `$schema` line is optional and
pays for itself: editors then autocomplete actions, parameters, and
finders as you type.

When a step fails, the HUD names the finder that missed, lists the
candidates it did see, and shows the screen outline at that moment. Fix
that one step and run again.

Point your HTTP client at `FlowTraffic.capture` — a `BaseClient` that forwards
and records, 40 lines in
[the example](../example/lib/data/recording_client.dart) — and each step also
carries the calls it made, as commands you can replay outside the app. Tap one
to copy it, or copy the whole run's calls from the execution panel.

## What to wire next

Each row is optional and independent — add one when you hit the need.

| You have | Add this |
| --- | --- |
| Setup a flow needs (seed data, a token, a reset) | `FlowHandlerRegistry.instance.register('app.reset', (params) async => {'ok': true})`, then call it as an `app.reset` step |
| `go_router`, nested navigators, or a shell Fanny cannot `pop` | `UiFlowConfig.configure(leaveRunnerShell: …, reopenFannyFlow: …, resetToHome: …)` |
| Your own design system (buttons, dialogs, loaders) | [Host hooks](host-hooks.md): `registerWidgetType`, `buttonTapResolver`, `enabledTest`, `loaderTest` — or the [`fanny-host-hooks`](../skills/fanny-host-hooks) skill |
| A translated UI | `UiTextResolver.lookup`, so `{"l10n": "action.save"}` resolves in every locale |
| Flows that must not run unattended in **Run All** | `"excludeFromRunAll": true` on the flow |

Without any of those, Fanny still works: it falls back to `Navigator.pop` /
`Navigator.push` around the run, and to Material finders for Material
widgets.

## A fuller flow

Once the first one is green, this is the shape real flows take — extract a
value, drag, scroll, type it back, confirm a dialog, assert the result
(plain Material widgets; the app in `example/` registers its own
design-system types instead):

```json
{
  "flows": [
    {
      "id": "close_job",
      "name": "Close job",
      "layer": "ui",
      "steps": [
        {
          "id": "suggest",
          "name": "Suggest title",
          "action": "app.suggest",
          "extract": { "title": "title" }
        },
        {
          "id": "drag_boiler",
          "name": "Drag boiler to Done",
          "action": "ui.drag",
          "params": {
            "fromKey": "jobBoiler",
            "toKey": "laneDone",
            "placement": "center"
          }
        },
        {
          "id": "scroll_note",
          "name": "Scroll to note",
          "action": "ui.scrollUntilVisible",
          "params": { "key": "noteField", "direction": "down" }
        },
        {
          "id": "enter_note",
          "name": "Enter note",
          "action": "ui.enterText",
          "params": { "key": "noteField", "text": "$vars.title" }
        },
        {
          "id": "tap_done",
          "name": "Tap done",
          "action": "ui.tap",
          "params": { "key": "doneButton" }
        },
        {
          "id": "confirm_done",
          "name": "Confirm dialog",
          "action": "ui.confirmDialog",
          "params": {
            "dialogType": "AlertDialog",
            "primaryType": "FilledButton",
            "button": "primary"
          }
        },
        {
          "id": "wait_done",
          "name": "Done is visible",
          "action": "ui.waitFor",
          "params": { "key": "doneLabel", "visible": true }
        }
      ]
    }
  ]
}
```

`app.suggest` is a host handler; `extract` puts its `title` into `$vars`,
and `ui.enterText` types it back two steps later.

## See a full catalog running

Open the [live demo](https://fannyflows.dev/) (or run
[`example/`](../example/) locally), tap **Automations**, pick **Finish job**
and tap **Run**: it resets the board, signs in through the `sign_in` fragment, adds
two jobs with the hidden `add_job` fragment (each one a drag into the Done
lane), picks a site, types `$vars.title`, confirms an `AppDialog` and reads
back **Done: …** — in Follow pace, so you can watch every step land.
