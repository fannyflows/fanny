<!-- Linked from README.md. Execution Time Machine overlay. -->

# Execution Time Machine

After a flow finishes (passed or failed), **View results** offers **Time
Machine** — a step timeline that projects each step’s captured frame so you
can scrub the run without replaying it.

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/time-machine.png?v=1.10.1" alt="Execution Time Machine" width="280" />
</p>

The step list under **View results** (after closing Time Machine) shows each
step’s status:

<p align="center">
  <img src="https://raw.githubusercontent.com/fannyflows/fanny/main/doc/images/view-results-steps.png?v=1.10.1" alt="View results step list" width="280" />
</p>

## Open it

1. Run a UI flow from Fanny until the HUD shows a finished or failed state.
2. Tap **View results** to open the Fanny flow / results panel.
3. Either:
   - Tap **Time Machine** in the results header — opens at the **first** step; or
   - Tap a **step row** in the results list — opens at that step (useful for the
     failed step) with its Before/After frames when both were captured.
4. Scrub the horizontal timeline, or use the **Previous step** / **Next step**
   buttons.

On compact layouts, opening **View results** after a failed or blocked step
opens Time Machine directly on that step. Close with **Exit Time Machine**
(`×`); the results panel stays underneath.

## What you see

- **Frame projection** — the selected step’s PNG. When both a before-gesture
  and after-step frame exist, a **Before / After** toggle switches between them.
- **Fallback** — if no pixel frame was stored (Fast pace, non-UI step, or
  capture unavailable), Fanny draws a clean overlay from the step’s
  `targetRect` / tap region and an action badge instead of a blank screen.
- **Step detail strip** — action, label, duration in ms, status / error, and
  any HTTP `curl` lines Fanny recorded for that step (omitted when none).

## Release-safe frame capture

PNG frames for Time Machine, `ui.screenshot`, failure reports, and
step-by-step guide export work in `--debug`, `--profile`, and `--release`
(including Flutter Web CanvasKit / SkWasm) when app content sits under a
[`FannyCaptureHost`](../lib/src/ui/fanny_capture_host.dart) — a
`RepaintBoundary` below Fanny’s HUD overlay:

```dart
MaterialApp(
  home: FannyCaptureHost(
    child: MyAppHome(),
  ),
);
```

| Option | Default | |
| --- | --- | --- |
| `enabled` | `true` | Set `false` to skip the boundary (debug / profile still use `debugLayer` when available). |
| `boundaryKey` | internal | Pass a host-owned `GlobalKey` when you already keep one for the boundary. |

Nested hosts are fine for pushed routes; the topmost mounted, non-zero-size
boundary wins. Unusable boundaries (unmounted or empty) are skipped without
throwing. Capture order is:

1. Optional `UiDriver.capturePngOverride` (host or test hook)
2. The registered `RepaintBoundary` from `FannyCaptureHost`
3. `debugLayer` fallback (debug / profile only)

The example app shows this setup.

## Memory and pace

- Frames live on each `StepResult` (`screenshot`, `beforeScreenshot`). A new
  run replaces the previous frames.
- **Follow** pace captures success / before PNGs.
- **Fast** pace skips success frames. Failures still capture when
  `UiFlowConfig.captureFailureScreenshots` is true.

## Step metadata

Each timeline chip uses the executed `StepResult`:

| Field | Use in Time Machine |
| --- | --- |
| `outcome` | Pass / fail / skip color on the chip |
| `screenshot` / `beforeScreenshot` | After / before projection and thumbs |
| `targetRect` | Fallback highlight when pixels are missing |
| `duration` | Detail strip (`…ms`) |
| `errorMessage` | Shown on failed / blocked steps |
| `curlCommands` | HTTP section when the host traffic capture wrote any |
