@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny_example/app/app.dart';
import 'package:fanny_example/main.dart';

/// Runs the flows the HUD's **Run All** runs, and fails the build on a failed
/// step. Written by `dart run fanny:fanny_gate --install`; yours to edit.
///
/// Five things a widget test needs, all of them below:
///
/// 1. **Wiring a test can reach.** Handlers, host hooks and config usually
///    live inside `main()`, where a test cannot call them. Pull them into a
///    function — `wireFanny();` here — and call it from `setUpAll`.
/// 2. **Fast pace, not Follow.** Follow captures a filmstrip PNG before every
///    tap, and capturing a frame is real async that a fake clock never
///    finishes: the tap simply never returns.
/// 3. **No real PNG capture**, for the same reason. Turn off failure
///    screenshots, and stub `UiDriver.capturePngOverride` so a
///    `ui.screenshot` step does not hang the gate.
/// 4. **Load the catalog outside `testWidgets`.** Reading the asset bundle is
///    real I/O and the clock inside a test body is fake, so that Future never
///    completes. `setUpAll` runs outside it.
/// 5. **Pump while the flow runs, against the real clock.** Steps wait on
///    frames, and a widget test only produces one when the tester says so;
///    deadlines are measured on `DateTime.now()`, so counting pumped ticks
///    gives a flow a fraction of its budget and looks exactly like a wedge.
///
/// https://github.com/lovemydocs/fanny/blob/main/doc/ci-gate.md has the long
/// version, including what this does not cover.

/// Flows **Run All** would run, in the same order.
///
/// Environment variables:
/// - `FANNY_GATE_ONLY=smoke,sign_in`: narrow to a comma-separated list of ids.
/// - `FANNY_GATE_TAGS=smoke,p0`: keep flows that carry every listed tag.
/// - `FANNY_GATE_EXCLUDE_TAGS=slow`: skip flows that carry any listed tag.
/// - `FANNY_GATE_PLAN=smoke`: read tags, excludeTags and only from
///   `fanny.plans.json` (or `FANNY_GATE_PLANS`). A set gate variable wins
///   over the same field on the plan.
/// - `FANNY_GATE_SHARD=1/4`: run shard `i` of `n` (1-based, round-robin on the
///   sorted list).
/// - `FANNY_GATE_QUARANTINE=id1,id2`: run these flows and report them, without
///   failing the build when they fail.
/// - `FANNY_GATE_FAIL_ON_FLAKY=1`: fail when any step passes only after retry.
/// - `FANNY_GATE_FAIL_ON_REPAIR=1`: fail when a failed step suggested a
///   selector repair (including quarantined flows).
/// - `FANNY_GATE_APPLY_REPAIRS=1`: write repaired finders into the flow JSON
///   files on disk when exporting repairs.
/// - `FANNY_REPORT_DIR=build/reports`: write per-flow JSON, consolidated
///   `junit.xml`, `cucumber.ndjson`, `batch.json`, and when a step suggested
///   a repair also `selector-repairs.json` / `selector-repairs.patch`.
List<FlowDefinition> _runnable(
  List<FlowDefinition> flows, {
  bool applyShard = true,
}) {
  final plan = _gatePlan();
  final onlyEnv = _csvEnv('FANNY_GATE_ONLY');
  final tagsEnv = _csvEnv('FANNY_GATE_TAGS');
  final excludeEnv = _csvEnv('FANNY_GATE_EXCLUDE_TAGS');
  final only = onlyEnv.isEmpty ? (plan?.only ?? const <String>{}) : onlyEnv;
  final tags = tagsEnv.isEmpty ? (plan?.tags ?? const <String>{}) : tagsEnv;
  final exclude = excludeEnv.isEmpty
      ? (plan?.excludeTags ?? const <String>{})
      : excludeEnv;
  final selected = [
    for (final flow in flows)
      if (!flow.hidden && !flow.excludeFromRunAll)
        if (only.isEmpty || only.contains(flow.id))
          if (_flowMatchesTags(flow.tags, tags, exclude)) flow,
  ]..sort((a, b) => a.id.compareTo(b.id));
  if (!applyShard) return selected;
  final shardRaw = Platform.environment['FANNY_GATE_SHARD'];
  final shard = _parseShard(
    (shardRaw == null || shardRaw.trim().isEmpty) ? plan?.shard : shardRaw,
  );
  if (shard == null) return selected;
  final (index, total) = shard;
  return [
    for (var i = 0; i < selected.length; i++)
      if (i % total == index - 1) selected[i],
  ];
}

bool _flowMatchesTags(
  Iterable<String> tags,
  Set<String> require,
  Set<String> exclude,
) {
  final have = tags.toSet();
  if (require.isNotEmpty && !require.every(have.contains)) return false;
  if (exclude.isNotEmpty && exclude.any(have.contains)) return false;
  return true;
}

class _GatePlan {
  _GatePlan({
    required this.only,
    required this.tags,
    required this.excludeTags,
    this.shard,
  });

  final Set<String> only;
  final Set<String> tags;
  final Set<String> excludeTags;
  final String? shard;
}

_GatePlan? _gatePlan() {
  final name = Platform.environment['FANNY_GATE_PLAN']?.trim() ?? '';
  if (name.isEmpty) return null;
  final path =
      Platform.environment['FANNY_GATE_PLANS']?.trim().isNotEmpty == true
      ? Platform.environment['FANNY_GATE_PLANS']!.trim()
      : 'fanny.plans.json';
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError(
      'FANNY_GATE_PLAN=$name but there is no plans file at $path.',
    );
  }
  final decoded = jsonDecode(file.readAsStringSync());
  final plans = decoded is Map ? decoded['plans'] : null;
  final body = plans is Map ? plans[name] : null;
  if (body is! Map) {
    throw StateError('No plan named "$name" in $path.');
  }
  Set<String> names(Object? raw) {
    if (raw is String) {
      return raw
          .split(',')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toSet();
    }
    if (raw is! List) return {};
    return {
      for (final entry in raw)
        if (entry != null && '$entry'.trim().isNotEmpty) '$entry'.trim(),
    };
  }

  return _GatePlan(
    only: names(body['only']),
    tags: names(body['tags']),
    excludeTags: names(
      body['excludeTags'] ?? body['exclude-tags'] ?? body['exclude_tags'],
    ),
    shard: body['shard'] is String ? body['shard'] as String : null,
  );
}

Set<String> _csvEnv(String name) => (Platform.environment[name] ?? '')
    .split(',')
    .map((id) => id.trim())
    .where((id) => id.isNotEmpty)
    .toSet();

(int, int)? _parseShard(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final parts = text.split('/');
  if (parts.length != 2) {
    throw FormatException(
      'FANNY_GATE_SHARD must be "i/n" (1-based), got "$raw".',
    );
  }
  final index = int.tryParse(parts[0].trim());
  final total = int.tryParse(parts[1].trim());
  if (index == null || total == null || total < 1 || index < 1 || index > total) {
    throw FormatException(
      'FANNY_GATE_SHARD must be "i/n" with 1 <= i <= n, got "$raw".',
    );
  }
  return (index, total);
}

void _writeReports(
  String dirPath,
  Map<FlowDefinition, FlowRunnerState> runs,
  int total,
) {
  if (runs.isEmpty) return;
  final dir = Directory(dirPath)..createSync(recursive: true);
  for (final entry in runs.entries) {
    final json = FlowRunReport.forRun(entry.key, entry.value);
    if (json != null) {
      File('${dir.path}/${entry.key.id}.json').writeAsStringSync(json);
    }
  }
  final junit = FlowJunitReport.forBatch(runs);
  if (junit != null) {
    File('${dir.path}/junit.xml').writeAsStringSync(junit);
  }
  final cucumber = FlowCucumberReport.forBatch(runs);
  if (cucumber != null) {
    File('${dir.path}/cucumber.ndjson').writeAsStringSync(cucumber);
  }
  final batch = FlowBatchReport.forBatch(
    runs,
    running: false,
    total: total,
  );
  File('${dir.path}/batch.json').writeAsStringSync(batch);
  _writeSelectorRepairs(dirPath, runs);
}

/// Writes `selector-repairs.json` and a unified `selector-repairs.patch` when
/// any failed step carried a `selectorRepair` suggestion. Returns how many
/// repairs were exported.
int _writeSelectorRepairs(
  String dirPath,
  Map<FlowDefinition, FlowRunnerState> runs,
) {
  final reports = <Map<String, dynamic>>[];
  for (final entry in runs.entries) {
    final raw = FlowRunReport.forRun(entry.key, entry.value);
    if (raw == null) continue;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      reports.add(decoded);
    } else if (decoded is Map) {
      reports.add(decoded.cast<String, dynamic>());
    }
  }
  final collected = SelectorRepairExport.collectFromReports(reports);
  if (collected.isEmpty) return 0;

  final sources = <String, String>{};
  final usable = <SelectorRepairRecord>[];
  for (final repair in collected) {
    if (!sources.containsKey(repair.flowFile)) {
      final file = File(repair.flowFile);
      if (!file.existsSync()) {
        debugPrint(
          'selector repair skipped: missing ${repair.flowFile}',
        );
        continue;
      }
      sources[repair.flowFile] = file.readAsStringSync();
    }
    usable.add(repair);
  }
  if (usable.isEmpty) return 0;

  final updated = SelectorRepairExport.applyAll(
    repairs: usable,
    sourcesByPath: sources,
  );
  final withLines = SelectorRepairExport.withLines(usable, updated);
  File('$dirPath/selector-repairs.json').writeAsStringSync(
    SelectorRepairExport.repairsJson(withLines),
  );
  File('$dirPath/selector-repairs.patch').writeAsStringSync(
    SelectorRepairExport.unifiedPatch(before: sources, after: updated),
  );
  if (_envFlag('FANNY_GATE_APPLY_REPAIRS')) {
    for (final entry in updated.entries) {
      File(entry.key).writeAsStringSync(entry.value);
    }
  }
  debugPrint('selector repairs: ${withLines.length}');
  return withLines.length;
}

/// Drives [cubit] to a terminal state, pumping frames the whole way.
///
/// The run is deliberately not awaited on its own: that deadlocks, because
/// the thing it is waiting for is the frames this loop produces.
Future<FlowRunnerState?> _runToEnd(
  WidgetTester tester,
  FlowRunnerCubit cubit,
  FlowDefinition flow, {
  Duration budget = const Duration(seconds: 90),
}) async {
  Object? crash;
  // Labels come from the expanded flow: the runner inlines every
  // `ui.runFlow` before it starts, so indexing the file on disk mislabels
  // every step after the first fragment.
  final expanded = FlowStepExpander.tryExpand(flow);
  final trail = <String>[];
  void record() {
    final state = cubit.state;
    trail.add(switch (state) {
      FlowRunnerStateRunning(:final currentStepIndex) =>
        'run  ${currentStepIndex + 1}/${expanded.steps.length} '
            '${expanded.steps[currentStepIndex].action} '
            '${expanded.steps[currentStepIndex].params}',
      FlowRunnerStateStepCompleted(:final completedStepIndex) =>
        'done ${completedStepIndex + 1}',
      FlowRunnerStateError(:final failedStepIndex, :final errorMessage) =>
        'FAIL ${failedStepIndex + 1}: $errorMessage',
      FlowRunnerStateFlowCompleted() => 'completed',
      _ => state.runtimeType.toString(),
    });
  }

  cubit.addListener(record);
  final run = cubit.runFlow(flow).catchError((Object e) => crash = e);

  final clock = Stopwatch()..start();
  const tick = Duration(milliseconds: 50);
  var terminal = false;
  while (clock.elapsed < budget) {
    await tester.pump(tick);
    final state = cubit.state;
    if (state is FlowRunnerStateFlowCompleted ||
        state is FlowRunnerStateError) {
      terminal = true;
      break;
    }
  }
  cubit.removeListener(record);

  if (trail.isNotEmpty) debugPrint('  ${trail.join('\n  ')}');
  if (!terminal) {
    // Not awaited: the run is wedged, and awaiting it here is how a gate
    // turns into a silent timeout instead of a report.
    debugPrint('  (no terminal state after ${budget.inSeconds}s)');
    final outline = UiDriver.screenOutlineLines();
    debugPrint('  screen: ${outline.length} rows');
    for (final line in outline.take(12)) {
      debugPrint('    $line');
    }
    return null;
  }
  await run;
  if (crash != null) fail('${flow.id} threw outside the runner: $crash');
  return cubit.state;
}

/// The failed steps in a terminal state, as lines a reader can act on.
///
/// When `FANNY_GATE_FAIL_ON_FLAKY=1` (or `true`), steps that passed only
/// after a retry are included as failures.
List<String> _failures(
  FlowRunnerState? state, {
  bool failOnFlaky = false,
}) => switch (state) {
  null => ['did not reach a terminal state inside the budget'],
  FlowRunnerStateError(
    :final flow,
    :final failedStepIndex,
    :final errorMessage,
  ) =>
    [
      '${flow.id} step ${failedStepIndex + 1} '
          '(${flow.steps[failedStepIndex].action}): $errorMessage',
    ],
  FlowRunnerStateFlowCompleted(:final flow, :final completedSteps) => [
    for (var i = 0; i < completedSteps.length; i++)
      if (completedSteps[i].outcome == StepOutcome.failed ||
          completedSteps[i].outcome == StepOutcome.blocked ||
          (failOnFlaky && completedSteps[i].outcome == StepOutcome.flaky))
        '${flow.id} step ${i + 1} (${completedSteps[i].outcome.name}): '
            '${completedSteps[i].errorMessage ?? 'no message'}',
  ],
  _ => ['did not reach a terminal state: ${state.runtimeType}'],
};

bool _envFlag(String name) {
  final value = (Platform.environment[name] ?? '').trim().toLowerCase();
  return value == '1' || value == 'true' || value == 'yes';
}

void main() {
  late List<FlowDefinition> flows;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    wireFanny();
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async =>
            Uint8List.fromList(List<int>.generate(32, (i) => i));
    // TODO(fanny): stub anything that leaves the process. `flutter test`
    // answers every real HTTP request with 400 by design, so a flow that
    // calls your API fails for a reason that says nothing about the app.
    // Swap the client your handlers use for a fake one here.
    flows = (await FlowCatalogLoader.load()).flows;
  });

  test('the catalog loads from the asset bundle', () {
    expect(
      flows,
      isNotEmpty,
      reason:
          'no catalog reached the test bundle — check your flows folder '
          '(FannyAssets.prefixes / flutter: assets:) holds at least one .json',
    );
    final allRunnable = _runnable(flows, applyShard: false);
    final shardRunnable = _runnable(flows);
    expect(allRunnable, isNotEmpty);
    debugPrint(
      'catalog: ${flows.length} flows, ${shardRunnable.length}/'
      '${allRunnable.length} runnable',
    );
  });

  testWidgets('every Run All flow passes', (tester) async {
    final failOnFlaky = _envFlag('FANNY_GATE_FAIL_ON_FLAKY');
    final failOnRepair = _envFlag('FANNY_GATE_FAIL_ON_REPAIR');
    final quarantine = _csvEnv('FANNY_GATE_QUARANTINE');
    final reportDir = (Platform.environment['FANNY_REPORT_DIR'] ?? '').trim();
    final runnable = _runnable(flows);
    final runs = <FlowDefinition, FlowRunnerState>{};
    final broken = <String>[];
    for (final flow in runnable) {
      await tester.pumpWidget(const FannyExampleApp());
      await tester.pump(const Duration(milliseconds: 100));

      final watch = Stopwatch()..start();
      final cubit = FlowRunnerCubit();
      final state = await _runToEnd(tester, cubit, flow);
      if (state != null) runs[flow] = state;
      final failures = _failures(state, failOnFlaky: failOnFlaky);
      final isQuarantined = quarantine.contains(flow.id);
      final badge = failures.isEmpty
          ? 'ok  '
          : (isQuarantined ? 'QUAR' : 'FAIL');
      debugPrint(
        '$badge ${flow.id} '
        '(${flow.steps.length} steps, ${watch.elapsed.inSeconds}s)',
      );
      if (isQuarantined && failures.isNotEmpty) {
        for (final line in failures) {
          debugPrint('  quarantined: $line');
        }
      } else {
        broken.addAll(failures);
      }
      await cubit.close();
    }

    var repairCount = 0;
    if (reportDir.isNotEmpty) {
      _writeReports(reportDir, runs, runnable.length);
      final patch = File('$reportDir/selector-repairs.json');
      if (patch.existsSync()) {
        final decoded = jsonDecode(patch.readAsStringSync());
        final list = decoded is Map ? decoded['repairs'] : null;
        repairCount = list is List ? list.length : 0;
      }
    }

    expect(broken, isEmpty, reason: broken.join('\n'));
    if (failOnRepair) {
      expect(
        repairCount,
        0,
        reason:
            'FANNY_GATE_FAIL_ON_REPAIR: $repairCount step(s) suggested a '
            'selector repair',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
