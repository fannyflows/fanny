<!-- Linked from README.md. -->

# HUD controls and icons

The live HUD is a compact bar over the app with the main actions for the
current state. Extra options — Inspect finders, Accessibility X-Ray, Pace, and
Ghost finger — live under **Tools**.

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/hud-running.png?v=1.10.2" alt="HUD running" width="240" />
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/hud-error-more.png?v=1.10.2" alt="HUD error with More menu" width="240" />
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/hud-finished.png?v=1.10.2" alt="HUD finished" width="240" />
</p>

## Primary bar by state

| Control | Icon | What it does |
| --- | --- | --- |
| Drag handle | `⋮⋮` rail | Repositions the HUD card |
| Status / name | status glyph + chevron | Expands or collapses the step list |
| **Tools** | tune (`Icons.tune`) | Expands the in-card Tools panel |
| Pause / Resume | pause / play | Pauses or resumes the running flow |
| Stop | stop | Stops the current run |
| Retry step | refresh | Retries the failed step (error state) |
| View results | assessment | Opens the Fanny flow / results panel |
| Rerun | replay | Reruns the flow from Home (when wired) |
| Close | close | Dismisses the HUD |
| More actions | `⋯` | Error overflow: Continue, Rerun, Copy failure report, Close |
| Exit overlay | close | Leaves the active Inspect / X-Ray mode |

**Buttons shown**

| State | Primary actions |
| --- | --- |
| Running | Tools · Pause/Resume · Stop |
| Error | Tools · Retry step · View results · More actions |
| Finished (passed) | Tools · Rerun* · View results · Close |
| Active overlay | Tools · Exit (current mode) |

\*Rerun appears only when the host provides `onRerun`.

## Tools panel

Tapping **Tools** expands a panel inside the HUD card. Tap **Tools** again, tap
outside the HUD, or choose a mode to close it.

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/hud-tools.png?v=1.10.2" alt="HUD Tools panel" width="260" />
</p>

| Section | Control | Activates |
| --- | --- | --- |
| Modes | **Inspect finders** | [Finder inspector](finder-inspector.md) |
| Modes | **Accessibility X-Ray** | [Accessibility X-Ray](accessibility-xray.md) |
| Preferences | **Pace** (Follow / Fast) | Segmented control for `UiFlowConfig.pace` |
| Preferences | **Ghost finger** (Off / On) | Segmented control for `UiFlowConfig.showGhostFinger` (Follow only) |

Inspect and X-Ray are mutually exclusive; open either from **Tools**.
[Time Machine](time-machine.md) opens from **View results** (header button or a
step row). See also [Finder inspector](finder-inspector.md) and
[Accessibility X-Ray](accessibility-xray.md).

## Contextual views

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/view-results-steps.png?v=1.10.2" alt="View results step list" width="280" />
</p>

- **Live captions & progress** — Follow pace shows the current step line and a
  thin progress bar under the header
  ([Field desk demo](field-desk-demo.md#ghost-finger-and-live-hud-captions)).
- **Step list & step detail** — expand the status row for the checklist; tap a
  step for detail, evidence, and curls. **View results** shows the same list
  after a run.
- **Selector Repair** — on a failed finder step, the detail sheet offers
  **Apply & rerun**, **Apply only**, and **Copy patch** (when a patch is
  attached) for a session-only fix ([Selector repair](selector-repair.md)).
