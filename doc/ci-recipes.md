# CI recipes

Short drop-in snippets for running a Fanny widget-test gate
(`test/flow_gate_test.dart`, created with `dart run fanny:fanny_gate --install`)
on CI providers other than GitHub Actions. Each recipe lints the catalog,
exports reports with `FANNY_REPORT_DIR`, and publishes `junit.xml` even when a
flow fails.

See [Run your flows in CI](ci-gate.md) for the full list of gate environment
variables (`FANNY_GATE_ONLY`, `FANNY_GATE_TAGS`, `FANNY_GATE_SHARD`,
`FANNY_GATE_QUARANTINE`, `FANNY_GATE_FAIL_ON_FLAKY`, `FANNY_REPORT_DIR`) and
[GitHub Action](ci-gate.md#github-action) for GitHub Actions.

## GitLab CI

`.gitlab-ci.yml`:

```yaml
fanny_gate:
  image: ghcr.io/cirruslabs/flutter:stable
  parallel: 2
  variables:
    FANNY_REPORT_DIR: build/fanny-reports
    FANNY_GATE_TAGS: smoke
  script:
    - flutter pub get
    - dart run fanny:fanny_lint --tag "$FANNY_GATE_TAGS"  # pubspec / assets/dev_flows
    - FANNY_GATE_SHARD="${CI_NODE_INDEX}/${CI_NODE_TOTAL}"
      flutter test test/flow_gate_test.dart
  artifacts:
    when: always
    paths:
      - build/fanny-reports/
    reports:
      junit: build/fanny-reports/junit.xml
```

Drop `parallel: 2` and `FANNY_GATE_SHARD` if you run the catalog in a single
job, or remove `FANNY_GATE_TAGS` to run every **Run All** flow.

## Azure DevOps

`azure-pipelines.yml`:

```yaml
pool:
  vmImage: ubuntu-latest

strategy:
  matrix:
    shard_1:
      FANNY_GATE_SHARD: 1/2
    shard_2:
      FANNY_GATE_SHARD: 2/2

variables:
  FANNY_REPORT_DIR: build/fanny-reports
  FANNY_GATE_TAGS: smoke

steps:
  - task: FlutterInstall@0
    inputs:
      channel: stable
  - script: |
      flutter pub get
      dart run fanny:fanny_lint --tag "$(FANNY_GATE_TAGS)"
      flutter test test/flow_gate_test.dart
    displayName: Run Fanny gate
    env:
      FANNY_REPORT_DIR: $(FANNY_REPORT_DIR)
      FANNY_GATE_TAGS: $(FANNY_GATE_TAGS)
      FANNY_GATE_SHARD: $(FANNY_GATE_SHARD)
  - task: PublishTestResults@2
    condition: succeededOrFailed()
    inputs:
      testResultsFormat: JUnit
      testResultsFiles: $(FANNY_REPORT_DIR)/junit.xml
      testRunTitle: Fanny Gate ($(FANNY_GATE_SHARD))
  - task: PublishPipelineArtifact@1
    condition: succeededOrFailed()
    inputs:
      targetPath: $(FANNY_REPORT_DIR)
      artifact: fanny-reports-$(System.JobName)
```

Remove `strategy.matrix` and `FANNY_GATE_SHARD` for a single-job run.

## Codemagic

`codemagic.yaml`:

```yaml
workflows:
  fanny-gate:
    name: Fanny Gate
    instance_type: linux_x2
    environment:
      flutter: stable
      vars:
        FANNY_REPORT_DIR: build/fanny-reports
        FANNY_GATE_TAGS: smoke
        FANNY_GATE_SHARD: 1/1
    scripts:
      - name: Install dependencies
        script: flutter pub get
      - name: Lint flow catalog
        script: dart run fanny:fanny_lint --tag "$FANNY_GATE_TAGS"
      - name: Run Fanny gate
        script: flutter test test/flow_gate_test.dart
        test_report: build/fanny-reports/junit.xml
    artifacts:
      - build/fanny-reports/**
```

To shard across parallel workflows, duplicate or parameterize the workflow with
`FANNY_GATE_SHARD: 1/2`, `2/2`, etc.

## Bitrise

`bitrise.yml`:

```yaml
format_version: '13'
default_step_lib_source: https://github.com/bitrise-io/bitrise-steplib.git

workflows:
  fanny-gate:
    envs:
      - FANNY_REPORT_DIR: build/fanny-reports
      - FANNY_GATE_TAGS: smoke
      - FANNY_GATE_SHARD: 1/1
    steps:
      - git-clone@8: {}
      - flutter-installer@0:
          inputs:
            - version: stable
      - script@1:
          title: Lint and run Fanny gate
          inputs:
            - content: |
                #!/usr/bin/env bash
                set -euo pipefail
                flutter pub get
                dart run fanny:fanny_lint --tag "$FANNY_GATE_TAGS"
                flutter test test/flow_gate_test.dart
      - script@1:
          title: Export JUnit to Bitrise Test Reports
          is_always_run: true
          inputs:
            - content: |
                #!/usr/bin/env bash
                set -euo pipefail
                if [ -f "$FANNY_REPORT_DIR/junit.xml" ] && [ -n "${BITRISE_TEST_RESULT_DIR:-}" ]; then
                  mkdir -p "$BITRISE_TEST_RESULT_DIR/fanny"
                  cp "$FANNY_REPORT_DIR/junit.xml" "$BITRISE_TEST_RESULT_DIR/fanny/junit.xml"
                  printf '{"test-name":"Fanny Gate"}\n' > "$BITRISE_TEST_RESULT_DIR/fanny/test-info.json"
                fi
      - deploy-to-bitrise-io@2:
          is_always_run: true
          inputs:
            - deploy_path: $FANNY_REPORT_DIR
```

## Live device runs

On any of the providers above, swap the `flutter test` step for a running debug
or profile build plus `fanny_ci` to produce the same `junit.xml`, per-flow JSON,
and `cucumber.ndjson` (with screenshots and `requests.sh`):

```sh
dart run fanny:fanny_ci \
  --vm-service-uri "$VM_URI" \
  --tag "$FANNY_GATE_TAGS" \
  --shard "$FANNY_GATE_SHARD" \
  --report-dir "$FANNY_REPORT_DIR" \
  --junit \
  --cucumber
```

## Selector repairs in CI

When a failed step includes a `selectorRepair` suggestion, the gate and
`fanny_ci` write two extra files under the report directory:

| File | Contents |
| --- | --- |
| `selector-repairs.json` | Flow file, step, old finder → new finder |
| `selector-repairs.patch` | Unified diff you can apply with `git apply` |

The failed step still fails the run. The patch is the suggested fix for the
catalog on disk.

### `fanny_ci` flags

| Flag | |
| --- | --- |
| `--repair-patch <path>` | Write the unified diff here (default `<report-dir>/selector-repairs.patch`) |
| `--apply-repairs` | Write the repaired finders into the flow JSON files |
| `--fail-on-repair` | Exit 1 when any failed step suggested a repair (including quarantined flows) |

```sh
dart run fanny:fanny_ci \
  --vm-service-uri "$VM_URI" \
  --report-dir build/fanny-reports \
  --junit \
  --fail-on-repair
```

### Widget-test gate

| Variable | |
| --- | --- |
| `FANNY_GATE_FAIL_ON_REPAIR=1` | Same as `--fail-on-repair` |
| `FANNY_GATE_APPLY_REPAIRS=1` | Same as `--apply-repairs` |

### GitHub Action

The composite action uploads the repair files with the rest of `report-dir`,
adds a **Selector repairs** table to the job summary, emits
`::notice file=…,title=Selector repaired::…` annotations on the flow JSON, and
exposes outputs:

| Output | |
| --- | --- |
| `repaired-count` | Number of suggested repairs |
| `repair-patch` | Path to `selector-repairs.patch` when one was written |

```yaml
- uses: fannyflows/fanny/ci-action@main
  id: fanny
  with:
    mode: gate
    working-directory: example
    fail-on-repair: 'true'
- run: |
    echo "repairs=${{ steps.fanny.outputs.repaired-count }}"
    if [ -n "${{ steps.fanny.outputs.repair-patch }}" ]; then
      git apply "${{ steps.fanny.outputs.repair-patch }}"
    fi
```
