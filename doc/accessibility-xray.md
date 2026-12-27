<!-- Linked from README.md. Accessibility audit action and HUD overlay. -->

# Accessibility X-Ray

Fanny can audit the live screen for common accessibility gaps and paint the
findings over the app while a flow HUD is open.

## `ui.auditA11y`

Runs an accessibility scan of the current route and returns structured
findings. Register it like any other `ui.*` step:

```json
{
  "id": "a11y",
  "name": "Audit accessibility",
  "action": "ui.auditA11y",
  "params": {
    "failOnError": true,
    "minTargetSize": 48,
    "checkContrast": true
  }
}
```

### Parameters

| Param | Default | Meaning |
| --- | --- | --- |
| `failOnError` | `true` | Throw when any issue is found (same convention as `ui.auditScreen`). `failOnIssues` is an accepted alias |
| `minTargetSize` | `48` | Minimum interactive width and height in logical pixels |
| `checkContrast` | `true` | Attempt WCAG AA contrast sampling when pixels are available |
| `checks` | all | Optional allow-list: `touchTarget`, `missingLabel`, `lowContrast` |

### Checks

1. **Touch target** — interactive semantics (`tap` / `longPress` / button /
   text field / toggled / checked / slider / link) whose rendered box is
   narrower or shorter than `minTargetSize`.
2. **Missing label** — interactive nodes (including images acting as
   controls) with no non-empty label, tooltip, or value. Descendant and
   merged semantics are walked so a child `Text` that supplies the name does
   not false-positive.
3. **Low contrast** — visible `RenderParagraph` text whose foreground color
   versus sampled background fails WCAG AA (4.5:1 normal, 3.0:1 large text).

The Fanny HUD subtree (`UiFlowConfig.hudHitTestToken`) is ignored so the
overlay never flags its own chrome.

### Result shape

```json
{
  "status": "ok",
  "action": "auditA11y",
  "issueCount": 2,
  "issues": [
    {
      "kind": "touchTarget",
      "message": "Touch target 32×32 is below 48×48",
      "summary": "Save",
      "severity": "error",
      "rect": { "left": 12, "top": 80, "width": 32, "height": 32 },
      "metrics": { "width": 32, "height": 32, "minTargetSize": 48 }
    }
  ],
  "counts": {
    "touchTarget": 1,
    "missingLabel": 1,
    "lowContrast": 0
  },
  "contrastChecked": false,
  "contrastSkippedReason": "No pixel capture available (contrast skipped; touch targets and labels still checked)",
  "minTargetSize": 48
}
```

Issues also appear in step results / Cucumber JSON like other action
payloads.

### Release and web

Touch-target and missing-label checks use only the semantics tree and
geometry. They do **not** call `RenderView.debugLayer`, so they work in
Flutter web release builds.

Contrast needs a pixel capture. When capture is unavailable (common on web
release), Fanny sets `contrastChecked: false`, fills
`contrastSkippedReason`, and still reports touch/label findings.

## HUD Accessibility X-Ray

With a flow HUD on screen, tap the accessibility icon next to Inspect.
Fanny scans the live app and paints color-coded boxes:

| Color role | Kind |
| --- | --- |
| Warm / red | Touch target below minimum |
| Highlight / blue | Missing label |
| Amber | Low contrast |

The summary panel shows counts by category (tap a chip to hide/show that
kind), a scrollable issue list, **Rescan**, and **Close**. Selecting an
issue emphasizes its box. Inspect, X-Ray, and Time Machine are mutually
exclusive.

On narrow phones (`< 480` wide) the control stays in the scrolling action
row with Inspect so the header does not crowd; pace and ghost controls
still hide until there is room.
