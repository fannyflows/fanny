# Fanny Flows documentation

Install Fanny (`package:fanny`), write flows, run them in CI or with an
agent, and read Flow Format 1.0. Start with [Why Fanny](why-fanny.md) or the
[Quick start](quickstart.md).

## Start here

| Page | What it covers |
| --- | --- |
| [Why Fanny](why-fanny.md) | Why flows live in the app as JSON, and how Fanny compares to other tools |
| [Quick start](quickstart.md) | Install, wire the runner, key widgets, write a first flow, what to wire next |
| [Write a flow with AI](write-flows-with-ai.md) | Four routes: editor skills, any chat model, live app, MCP |
| [Drive the app from an AI agent (MCP)](mcp.md) | Author with `fanny_mcp`, replay without a model |
| [HUD controls and icons](hud.md) | Primary bar, Tools panel, contextual views |
| [Field desk demo](field-desk-demo.md) | Ghost finger / captions, **Watch Fanny work**, **Break the app**, example app |

## Getting a flow

| Page | What it covers |
| --- | --- |
| [Flow catalog folders](flow-folders.md) | Where Fanny looks for JSON flows: defaults, `FannyAssets` / `UiFlowConfig`, pubspec `fanny: flows:`, CLI |
| [Skills](skills.md) | Installing the four bundled skills, and what to ask each one for |
| [Write a flow with an AI model](ai-flow-prompt.md) | The prompt to paste into any chat, how to fill its blanks with `fanny_context`, and what to check before you save |
| [Worked examples](ai-flow-examples.md) | Four journeys end to end, including a step that misses and gets fixed |
| [Record a flow](recording.md) | Tapping through the app instead of describing it, and handing the recording to a model |
| [Finder inspector](finder-inspector.md) | Tools → Inspect finders: tap a widget, read ranked finders, copy step JSON |
| [Accessibility X-Ray](accessibility-xray.md) | `ui.auditA11y` and Tools → Accessibility X-Ray overlay |
| [Execution Time Machine](time-machine.md) | View results → Time Machine (header or step row; release-safe capture) |
| [Named screenshots](named-screenshots.md) | `ui.screenshot` for demo/manual PNGs; Export → Screenshots |

## Writing and running steps

| Page | What it covers |
| --- | --- |
| [Flow Format 1.0](../spec/README.md) | Portable `1.0` contract: [behaviour](../spec/SPEC.md), [inventory](../spec/inventory.md), [schema](../spec/schema/1.0.json), [conformance](../spec/conformance/) |
| [Flow reference](reference.md) | Every `ui.*` action, the finder parameters, `require` / `expect`, evidence, `$` interpolation including `$random.*`, and every lint rule with its severity |
| [Selector repair](selector-repair.md) | One-tap apply of a `selectorRepair` suggestion to a session flow copy in the HUD |
| [Host hooks](host-hooks.md) | Teaching Fanny your design system: widget types, dialogs, loaders, translations, a host-fetched catalog, the HTTP interceptor |
| [Demo mode](demo-mode.md) | Polished walkthroughs with narration |
| [Reports](reports.md) | Cucumber HTML, step-by-step Markdown and HTML guides, failure screenshots, and the calls each step made |
| [Secret masking](secrets.md) | Register secrets so JSON, JUnit, Cucumber, failure reports and exports replace them with `***` |
| [Let a tool drive the build](service-extensions.md) | The `ext.fanny.*` service extensions an agent drives: outline, step, run, report, recording |
| [Run your flows in CI](ci-gate.md) | Driving the catalog from `flutter test`: the five things a host wires, the gotchas, and what a gate does not cover |
| [CI recipes](ci-recipes.md) | Drop-in gate snippets with JUnit publishing for GitLab CI, Azure DevOps, Codemagic, and Bitrise |

## Elsewhere in the repo

- [API reference](https://pub.dev/documentation/fanny/latest/) — dartdoc for the public API
- [`spec/`](../spec/README.md) — Flow Format 1.0 (SPEC, schema, conformance, changelog)
- [`example/`](../example/) — Field desk, the demo app that wires every host hook
- [`packages/fanny_mcp`](../packages/fanny_mcp) — MCP companion for coding agents
- [@fannyflows/web](https://github.com/fannyflows/fanny-web) - web SDK (not on npm yet; `npm install git+https://github.com/fannyflows/fanny-web.git`)
- [`skills/`](../skills) — the skills the package ships
- [Claude Code plugin](claude-code-plugin.md) — install those skills with `/plugin marketplace add fannyflows/fanny`
- [`CHANGELOG.md`](../CHANGELOG.md) · [`CONTRIBUTING.md`](../CONTRIBUTING.md)
