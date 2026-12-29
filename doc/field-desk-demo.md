# Field desk demo

The [`example/`](../example/) app is **Field desk**, the live demo at
[fannyflows.dev/demo](https://fannyflows.dev/demo/). This page
covers the Follow-pace visuals and the one-tap entry points visitors see
without opening Automations.

## Ghost finger and live HUD captions

In **Follow** pace, Fanny paints a ghost finger over the live UI and shows a
short caption for the step that is about to run. Both are controlled by
`UiFlowConfig.showGhostFinger` (default `true`).

| Pace | Ghost finger | Step captions |
| --- | --- | --- |
| **Follow** | Yes, when `showGhostFinger` is on | Yes, when `showGhostFinger` is on |
| **Fast** | Never | Never |
| **Demo** | Always (tap cue) | Lower-third narration — see [Demo mode](demo-mode.md) |

Fast always skips the overlay, so CI / gate runs stay overhead-free even if
the flag is left on. The live HUD **Tools** panel (Ghost finger **Off / On**)
can flip the flag mid-run; hosts can also pass `showGhostFinger` to
`UiFlowConfig.configure`.

## Watch Fanny work

The floating **Watch Fanny work** card (EN) / **Mira a Fanny trabajar** (ES)
appears once per process on first open. Dismiss it with the **×** in the
corner (tooltip **Not now** / **Ahora no**); it does not return for the rest
of the session.

Tapping **Watch Fanny work** starts the same **Run all** batch Automations
would run, in Follow pace, with the ghost finger and captions on. Flows that
need a session sign in themselves — no credentials hunt, no Automations menu.
A compact **Starting demo…** / **Iniciando demo…** chip appears immediately
so the first launch never looks frozen while the catalog warms and the HUD
mounts. The example also preloads the flow catalog after the first frame.

The card also carries **Break the app** as a secondary action so visitors can
open the failure lab without a second control on the login form. On the login
screen, that card is the sole Fanny entry point.

## Break the app

**Break the app** (EN) / **Rompe la app** (ES) sits in the Field desk header
and on the **Watch Fanny work** starter card so visitors do not have to dig
into Settings to find the failure lab.

It opens a compact sheet (dialog on wide screens) with three real modes:

| Option | Lab switch | Flow (Follow pace) |
| --- | --- | --- |
| Broken layout | `brokenLayout` | `audit_overflow` |
| Flaky sync | `flakySync` | `flaky_sync` |
| Offline | `offline` | `offline_recovery` |

Each option arms the matching Settings switch and launches that flow so Fanny
can catch or recover from the failure on screen. **Reset lab switches** /
**Restaurar laboratorio** clears the three fault toggles in one tap when any
are active (the host-catalog preference is left alone).

The same switches still live under Settings → Automation lab for flows that
flip them themselves.

## Field desk as the example app

The [`example/`](../example/) app is a small field-service app with a
responsive shell, a dashboard, the Open/Done board, job detail, scheduling, an
inbox and settings. It ships its own design system, so it wires every host hook
a real app needs — `registerWidgetType` per button variant, `buttonTapResolver`,
`enabledTest`, `loaderTest`, `iconResolver`, `dialogTypeNames` so a flow can
name its dialog, `UiTextResolver.lookup` in English and Spanish, and
`FannyAssets.extraCatalog` for the **Host** badge.

Around 20 flows cover the surface: `repeat`, `retry`, `continueOnFail`,
`alwaysRun` cleanup, `when.platform` / `when.visible`, `ui.auditScreen`,
finders by `icon` / `label` / `below`, and `$today+2d` / `$timestamp`.
Settings has an **automation lab** (broken layout, flaky sync, offline, host
catalog) so the failure paths are reproducible on demand.

Those catalogs are maintained in
[fannyflows/demo-flows](https://github.com/fannyflows/demo-flows) and pinned
by [`example/demo_flows.lock`](../example/demo_flows.lock). To bump the pin,
update the lock to a new tag and run
`dart run tool/sync_demo_flows.dart` from the repository root (CI checks
with `--check`).

```bash
cd example && flutter run -d chrome
```

Or watch it without cloning: the [live demo](https://fannyflows.dev/demo/)
opens Field desk with Follow pace, the ghost finger, and the quick starts above.
