# Fanny documentation

[`README.md`](../README.md) is the short version: what Fanny is, how to
install it, and a first flow in five steps. Everything else lives here.

## Getting a flow

| Page | What it covers |
| --- | --- |
| [Quick start](quickstart.md) | The five integration steps in full, what to wire next, and a fuller flow than the smoke test |
| [Flow catalog folders](flow-folders.md) | Where Fanny looks for JSON flows: defaults, `FannyAssets` / `UiFlowConfig`, pubspec `fanny: flows:`, CLI |
| [Field desk demo](field-desk-demo.md) | Ghost finger / live captions, **Watch Fanny work**, and **Break the app** |
| [Skills](skills.md) | Installing the four bundled skills, and what to ask each one for |
| [Write a flow with an AI model](ai-flow-prompt.md) | The prompt to paste into any chat, how to fill its blanks with `fanny_context`, and what to check before you save |
| [Worked examples](ai-flow-examples.md) | Four journeys end to end, including a step that misses and gets fixed |
| [Record a flow](recording.md) | Tapping through the app instead of describing it, and handing the recording to a model |
| [Finder inspector](finder-inspector.md) | Tools → Inspect finders: tap a widget, read ranked finders, copy step JSON |
| [Accessibility X-Ray](accessibility-xray.md) | `ui.auditA11y` and Tools → Accessibility X-Ray overlay |
| [Execution Time Machine](time-machine.md) | View results → Time Machine (header or step row; release-safe capture) |
| [README screenshots](screenshots.md) | Regenerating `doc/images/` stills and `doc/fanny_demo.gif` |
| [Named screenshots](named-screenshots.md) | `ui.screenshot` for demo/manual PNGs; Export → Screenshots |

## Writing and running steps

| Page | What it covers |
| --- | --- |
| [Flow reference](reference.md) | Every `ui.*` action, the finder parameters, `require` / `expect`, evidence, `$` interpolation, and every lint rule with its severity |
| [Selector repair](selector-repair.md) | One-tap apply of a `selectorRepair` suggestion to a session flow copy in the HUD |
| [Host hooks](host-hooks.md) | Teaching Fanny your design system: widget types, dialogs, loaders, translations, a host-fetched catalog, the HTTP interceptor |
| [Cucumber reports](reports.md) | Exporting a run with step results, failure screenshots and the calls each step made, and reading it as HTML |
| [Let a tool drive the build](service-extensions.md) | The `ext.fanny.*` service extensions an agent drives: outline, step, run, report, recording |
| [Run your flows in CI](ci-gate.md) | Driving the catalog from `flutter test`: the five things a host wires, the gotchas, and what a gate does not cover |
| [CI recipes](ci-recipes.md) | Drop-in gate snippets with JUnit publishing for GitLab CI, Azure DevOps, Codemagic, and Bitrise |

## Elsewhere in the repo

- [API reference](https://pub.dev/documentation/fanny/latest/) — dartdoc for the public API
- [`schema/fanny-flow.schema.json`](../schema/fanny-flow.schema.json) — the flow JSON schema
- [`example/`](../example/) — Field desk, the demo app that wires every host hook
- [`skills/`](../skills) — the skills the package ships
- [`CHANGELOG.md`](../CHANGELOG.md) · [`CONTRIBUTING.md`](../CONTRIBUTING.md)
