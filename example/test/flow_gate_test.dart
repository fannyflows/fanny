@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fanny_example/app/app.dart';
import 'package:fanny_example/data/recording_client.dart';
import 'package:fanny_example/features/demo/demo_start.dart';
import 'package:fanny_example/main.dart';

/// The gate: the example's catalog fails this build when a step fails.
///
/// `FlowRunnerCubit` is the whole run loop and imports no Material, no
/// `BuildContext` and no Overlay — the HUD watches it, it does not drive it.
/// So a widget test runs the same flows the HUD runs, and a failed step is a
/// failed test. `dart run fanny:fanny_gate --install` writes a host this
/// file; what follows is hand-written.
/// `example/test/gate_template.dart` is the generator's own output.
///
/// What a host has to do, and all of it is here or in `lib/main.dart`:
///
/// 1. **Make the wiring reachable.** The example's used to live inside
///    `main()`; it is `wireFanny()` now, which this calls.
/// 2. **Pump while the flow runs.** The steps wait for frames and a widget
///    test only produces them on `pump`, so awaiting a run without pumping
///    deadlocks. [_runToEnd] is the whole trick.
/// 3. **Keep the steps that ask a person out of it.** `ui.ask` and
///    `ui.confirm` open a dialog through `HumanPrompt.contextResolver` and
///    throw without one. The only flow here that uses them, `ask_for_note`,
///    is already `excludeFromRunAll`; a host that wants one in the gate has
///    to register a resolver that answers it.
/// 4. **Stub what leaves the process.** `flutter test` fails every real HTTP
///    request by design, so a flow with an `app.http`-style step fails for a
///    reason that has nothing to do with the app.
///
/// What this does NOT answer: a real build. A fake clock is what buys the
/// ten seconds, and it is not a browser. `.github/workflows/device.yml`
/// covers that nightly, driving the same flows through `ext.fanny.*` on a
/// real Chrome — see `doc/ci-gate.md`. Nothing here depends on one.
///
/// Environment variables used by CI:
/// - `FANNY_GATE_ONLY=smoke,theme_tour`: narrow to listed flow ids.
/// - `FANNY_GATE_QUARANTINE=id1,id2`: run and report without failing the build.
/// - `FANNY_GATE_FAIL_ON_FLAKY=1`: fail when a step passes only after retry.
/// - `FANNY_GATE_FAIL_ON_REPAIR=1`: fail when a failed step suggested a repair.
/// - `FANNY_GATE_APPLY_REPAIRS=1`: write repaired finders into flow JSON files.
/// - `FANNY_REPORT_DIR=build/reports`: write per-flow JSON, `junit.xml`,
///   `cucumber.ndjson`, `batch.json`, and when needed `selector-repairs.json`
///   / `selector-repairs.patch`.

/// A stand-in for jsonplaceholder.typicode.com.
///
/// `flutter test` answers every real request with 400 on purpose, and
/// `http_session` asserts `statusCode == 200`, so without this the gate fails
/// for a reason that says nothing about the app. The app's own `app.http`
/// handler still runs — only the socket is faked, which is the layer a gate
/// should be faking.
http.Client _jsonPlaceholder() => MockClient((request) async {
  final path = request.url.path;
  if (path == '/users/1') {
    return http.Response(
      jsonEncode({'id': 1, 'name': 'Leanne Graham'}),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path == '/posts' && request.method == 'GET') {
    return http.Response(
      jsonEncode([
        {'userId': 1, 'id': 1, 'title': 'sunt aut facere'},
      ]),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path == '/posts' && request.method == 'POST') {
    return http.Response(
      jsonEncode({'id': 101}),
      201,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response('{}', 404);
});

/// Flows the HUD's **Run All** would run, in the same order.
List<FlowDefinition> _runnable(List<FlowDefinition> flows) {
  final only = _csvEnv('FANNY_GATE_ONLY');
  return [
    for (final flow in flows)
      if (!flow.hidden && !flow.excludeFromRunAll)
        if (only.isEmpty || only.contains(flow.id)) flow,
  ]..sort((a, b) => a.id.compareTo(b.id));
}

Set<String> _csvEnv(String name) => (Platform.environment[name] ?? '')
    .split(',')
    .map((id) => id.trim())
    .where((id) => id.isNotEmpty)
    .toSet();

bool _envFlag(String name) {
  final value = (Platform.environment[name] ?? '').trim().toLowerCase();
  return value == '1' || value == 'true' || value == 'yes';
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
/// The run is not awaited directly: a step's waits are real frames and real
/// timers, and in a widget test both only move when the tester says so.
Future<FlowRunnerState?> _runToEnd(
  WidgetTester tester,
  FlowRunnerCubit cubit,
  FlowDefinition flow, {
  Duration budget = const Duration(seconds: 90),
}) async {
  Object? crash;
  // Labels come from the expanded flow, not the one on disk: the runner
  // inlines every `ui.runFlow` before it starts, so step 2 of `smoke` is the
  // first step of `sign_in`, and indexing the original mislabels everything
  // after the first fragment.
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

  // The budget is real seconds, not pumped ones. Every wait in the driver
  // deadlines on `DateTime.now()` while waking on `endOfFrame`, so a widget
  // test has to supply frames fast and let the real clock run: counting the
  // pumped 50ms ticks instead gave the flow about three real seconds, which
  // looks exactly like a wedged run and is not one.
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
    // Deliberately not awaited: the run is wedged, and awaiting it here is
    // what turned the first version of this file into a ten-minute silence.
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

void main() {
  late List<FlowDefinition> flows;

  // The catalog is loaded here and not in a testWidgets body on purpose:
  // reading the asset bundle is real I/O, and inside testWidgets the clock is
  // fake, so that Future never completes — the first version of this file sat
  // there for the full ten-minute timeout and reported nothing. setUpAll runs
  // outside the fake clock; `tester.runAsync` is the way out from inside a
  // test.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    wireFanny();
    // Keep the once-per-session demo card off the tree so login finders and
    // board taps stay clear while gated flows drive the live app.
    DemoStartSession.consume();
    // Fast, not the demo's Follow. Follow means watchable: lead-in delays,
    // a longer settle, and a filmstrip PNG before every tap — and capturing a
    // frame is real async that a widget test's fake clock never finishes. A
    // tap under Follow simply never returns here; under Fast the same tap
    // takes milliseconds. This one line was the difference between a wedged
    // harness and a working one.
    UiFlowConfig.pace.value = UiFlowPace.fast;
    // And no PNG on a failure, for the same reason: capturing a frame never
    // completes under the fake clock, so a failing step would hang instead of
    // naming itself and the gate would report a timeout rather than the step
    // that broke. The finder, the candidates and the screen outline still
    // come back.
    UiFlowConfig.captureFailureScreenshots = false;
    // `ui.screenshot` always captures; stub the frame so named shots do not
    // wedge the gate the way failure PNGs would.
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async =>
            Uint8List.fromList(List<int>.generate(32, (i) => i));
    exampleHttp = RecordingClient(
      capture: exampleCurlCapture,
      inner: _jsonPlaceholder(),
    );
    flows = (await FlowCatalogLoader.load()).flows;
  });

  test('the catalog loads from the asset bundle', () {
    expect(
      flows,
      isNotEmpty,
      reason:
          'no catalog *.json reached the test bundle '
          '(check your flows folder / FannyAssets.prefixes) — '
          'the gate has nothing to run',
    );
    expect(_runnable(flows), isNotEmpty);
    debugPrint(
      'catalog: ${flows.length} flows, ${_runnable(flows).length} runnable',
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
