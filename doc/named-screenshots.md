<!-- Linked from README.md. High-resolution PNGs for demos and manuals. -->

# Named screenshots

Capture a high-resolution PNG at a point in a flow for reports, presentations,
manuals, and demos. The step always runs (Follow and Fast). The image is **not**
part of Time Machine, Cucumber, JSON, or JUnit — those stay as they are.

## Flow step

```json
{
  "id": "shot_board",
  "name": "Board overview",
  "action": "ui.screenshot",
  "params": {
    "name": "board-overview",
    "caption": "Kanban board after login"
  }
}
```

| Param | Required | Meaning |
| --- | --- | --- |
| `name` | yes | Identifier and file stem (`board-overview.png`) |
| `caption` | no | Label kept with the shot for export |
| `key` | no | Capture only that `ValueKey` widget; omit for the full frame |
| `pixelRatio` | no | Capture scale; default is the device pixel ratio |

In `--release` (and on the live web demo), wrap app content in
[`FannyCaptureHost`](time-machine.md#release-safe-frame-capture) so the
frame is not empty.

## Where the images go

Shots for the current run live in memory (`FannyNamedScreenshots`).

The example **Guided tour** flow captures a few named shots so the live demo
has something to export after a run.

**View results → Export → Screenshots** (shown only when the run has named
shots and the host registered `UiFlowConfig.exportRunFile`) writes:

1. `fanny-screenshots.json` — name, caption, and file name for each shot
2. One PNG per shot (`{name}.png`)

through the same host export hook Cucumber uses. Fanny does not write files
itself.

**From host code or `flutter test`:**

```dart
for (final shot in FannyNamedScreenshots.items) {
  await File('build/demos/${shot.fileName}').writeAsBytes(shot.bytes);
}
FannyNamedScreenshots.clear();
```

`FannyNamedScreenshots.byName('board-overview')` returns one shot;
`clear()` drops the store.
