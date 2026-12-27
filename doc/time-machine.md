<!-- Linked from README.md. Execution Time Machine overlay. -->

# Execution Time Machine

After a flow finishes (passed or failed), **View results** offers **Time
Machine** — a step timeline that projects each step’s captured frame so you
can scrub the run without replaying it.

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
opens Time Machine directly on that step. Time Machine is **not** under the
live HUD **Tools** panel. Inspect and Accessibility X-Ray stay on Tools; Time
Machine lives on View results. Close with **Exit Time Machine** (`×`); the
results panel stays underneath.

## What you see

- **Frame projection** — the selected step’s PNG. When both a before-gesture
  and after-step frame exist, a **Before / After** toggle switches between them.
- **Fallback** — if no pixel frame was stored (Fast pace, non-UI step, or
  capture unavailable), Fanny draws a clean overlay from the step’s
  `targetRect` / tap region and an action badge instead of a blank screen.
- **Step detail strip** — action, label, duration in ms, status / error, and
  any HTTP `curl` lines Fanny recorded for that step (omitted when none).

## Release-safe frame capture

Follow-pace filmstrip frames used to come only from
`RenderView.debugLayer`. In Flutter `--release` builds — including the GitHub
Pages web demo — that layer is null, so no PNGs were stored.

Hosts wrap the live app child (under Fanny’s HUD / ghost / highlight overlay
entries) in [`FannyCaptureHost`](../lib/src/ui/fanny_capture_host.dart):

```dart
MaterialApp(
  home: FannyCaptureHost(
    child: MyAppHome(),
  ),
);
```

Nested hosts are fine for pushed routes; the topmost mounted boundary wins.
Capture order is:

1. Optional `UiDriver.capturePngOverride` (host or test hook)
2. The registered `RepaintBoundary` from `FannyCaptureHost`
3. Legacy `debugLayer` fallback (debug / profile)

The Field desk example wires `FannyCaptureHost` on home and on job / site
pushes so the `--release` demo stores real step frames for Time Machine.

## Memory and pace

- Frames live on each `StepResult` (`screenshot`, `beforeScreenshot`). A new
  run replaces the previous `completedSteps` list; `FlowRunArchive.clear()`
  drops the prior archived run when the next HUD launch starts.
- **Follow** pace captures success / before PNGs at a reduced pixel ratio.
- **Fast** pace skips success frames (CI-friendly). Failures still capture
  when `UiFlowConfig.captureFailureScreenshots` is true.
- Widget tests that drive a fake clock should keep failure capture off (or
  set `capturePngOverride`) so `toImage` does not hang the harness.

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
