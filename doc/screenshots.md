<!-- Linked from CONTRIBUTING.md and doc/README.md. -->

# README screenshots

Stills under [`doc/images/`](images/) and the pub.dev demo GIF at
[`doc/fanny_demo.gif`](fanny_demo.gif) are produced by tagged Flutter tests so
they stay in sync with the live HUD.

## Regenerate locally

From the package root (needs the Flutter SDK fonts under
`$FLUTTER_ROOT/bin/cache/artifacts/material_fonts`):

```bash
flutter pub get
flutter test test/screenshots --tags screenshots

cd example
flutter pub get
flutter test test/screenshots --tags screenshots
```

The first command writes PNGs into `doc/images/`. The second overwrites
`doc/fanny_demo.gif` from a full Demo-pace `guided_tour` run of Field desk
(sign-in through the final dashboard step; ghost finger + captions; kept
under 4 MB by lowering fps/colors/scale, not by cutting the tour short).

Regular `flutter test` excludes the `screenshots` tag (see `dart_test.yaml`
and `.github/workflows/ci.yml`), so CI stays fast.

## What gets written

| File | Source |
| --- | --- |
| `doc/images/hud-running.png` | Live HUD, running |
| `doc/images/hud-tools.png` | Tools panel open |
| `doc/images/hud-finished.png` | Finished (passed) |
| `doc/images/hud-error-more.png` | Error + More actions |
| `doc/images/a11y-xray.png` | Accessibility X-Ray |
| `doc/images/finder-inspector.png` | Finder inspector |
| `doc/images/time-machine.png` | View results → Time Machine |
| `doc/images/time-machine-before.png` | Time Machine Before frame |
| `doc/images/view-results-steps.png` | View results step list (statuses) |
| `doc/images/cucumber-export.png` | View results → Export / Copy (Cucumber) |
| `doc/images/selector-repair.png` | Failed step detail + Suggested repair |
| `doc/images/flow-catalog.png` | FlowRunnerPage catalog / launcher |
| `doc/fanny_demo.gif` | Full Demo-pace `guided_tour` run (sign-in → tour complete), under 4 MB (also listed in `pubspec.yaml` `screenshots:`) |

## CI

[`.github/workflows/screenshots.yml`](../.github/workflows/screenshots.yml)
regenerates on `workflow_dispatch` and on pushes to `main` that touch HUD /
example / harness paths. When outputs change it opens or updates a
`docs/readme-screenshots` pull request. Commits that only change
`doc/images/**` or `doc/fanny_demo.gif` do not re-trigger the workflow.
