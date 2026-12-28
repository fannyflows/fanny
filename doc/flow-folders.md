<!-- Linked from README Quick start. Keep the README to one line; details live here. -->

# Flow catalog folders

Fanny loads every `*.json` catalog under one or more asset folders. The
default is `assets/dev_flows/`. Subfolders count — list the parent once.

## Runtime (the app)

`FannyAssets.prefixes` is what the catalog loader reads. Change it before
`FlowRunnerPage` opens:

```dart
// Replace the default list (package assets work too):
FannyAssets.setPrefixes([
  'assets/qa_flows/',
  'packages/oz_checkout/flows/',
]);

// Or via configure:
UiFlowConfig.configure(
  flowFolders: ['assets/qa_flows/', 'packages/oz_checkout/flows/'],
);

// Older apps can still append:
FannyAssets.prefixes.add('assets/qa_flows/');
```

Declare each folder under `flutter: assets:` in the host `pubspec.yaml`
(or ship it from a package that already does).

## CLI and CI

When you omit the catalog path, `fanny_lint` (and `fanny_context --catalog`)
resolve folders in this order:

1. Explicit CLI args / action `flows-dir` input
2. `fanny: flows:` in the host `pubspec.yaml`
3. `assets/dev_flows`

```yaml
# pubspec.yaml
fanny:
  flows:
    - assets/qa_flows/
    - packages/oz_checkout/flows/

flutter:
  assets:
    - assets/qa_flows/
```

```bash
dart run fanny:fanny_lint                 # pubspec or default
dart run fanny:fanny_lint assets/qa_flows # explicit wins
dart run fanny:fanny_lint --print-dirs    # show what would be used
```

The composite GitHub Action leaves `flows-dir` empty by default so it follows
the same resolution. Pass `flows-dir:` when a workflow should pin a folder.

## Recording export

Save an exported recording under your flows folder (`assets/dev_flows/` by
default, or whatever `fanny: flows:` / `FannyAssets.prefixes` names).
