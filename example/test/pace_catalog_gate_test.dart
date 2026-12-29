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

/// Catalog gate under Demo or Follow pace with wall-clock deadlines.
///
/// The Fast gate in [flow_gate_test.dart] skips lead-in / dwell / filmstrip.
/// This file closes that gap: set `FANNY_PACE=demo` or `follow`, stub PNG
/// capture so the fake clock does not wedge on `toImage`, and pump until
/// every Run All flow finishes. Intentionally-failing flows stay out via
/// `excludeFromRunAll` (e.g. `cucumber_failure_demo`).
///
/// Optional: `FANNY_GATE_ONLY`, `FANNY_GATE_SHARD=i/n`,
/// `FANNY_GATE_QUARANTINE`, `FANNY_GATE_FAIL_ON_FLAKY`.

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

UiFlowPace _paceFromEnv() {
  final raw = (Platform.environment['FANNY_PACE'] ?? 'demo')
      .trim()
      .toLowerCase();
  return switch (raw) {
    'follow' => UiFlowPace.follow,
    'fast' => UiFlowPace.fast,
    _ => UiFlowPace.demo,
  };
}

List<FlowDefinition> _runnable(List<FlowDefinition> flows) {
  final only = _csvEnv('FANNY_GATE_ONLY');
  final list = [
    for (final flow in flows)
      if (!flow.hidden && !flow.excludeFromRunAll)
        if (only.isEmpty || only.contains(flow.id)) flow,
  ]..sort((a, b) => a.id.compareTo(b.id));
  return _applyShard(list);
}

List<FlowDefinition> _applyShard(List<FlowDefinition> flows) {
  final raw = (Platform.environment['FANNY_GATE_SHARD'] ?? '').trim();
  if (raw.isEmpty) return flows;
  final parts = raw.split('/');
  if (parts.length != 2) return flows;
  final index = int.tryParse(parts[0].trim());
  final total = int.tryParse(parts[1].trim());
  if (index == null ||
      total == null ||
      index < 1 ||
      total < 1 ||
      index > total) {
    return flows;
  }
  return [
    for (var i = 0; i < flows.length; i++)
      if (i % total == index - 1) flows[i],
  ];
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

Future<FlowRunnerState?> _runToEnd(
  WidgetTester tester,
  FlowRunnerCubit cubit,
  FlowDefinition flow, {
  Duration budget = const Duration(minutes: 3),
}) async {
  Object? crash;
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
  if (!terminal) {
    debugPrint(
      '  (no terminal state for ${flow.id} after ${budget.inSeconds}s)',
    );
    return null;
  }
  await run;
  if (crash != null) fail('${flow.id} threw outside the runner: $crash');
  return cubit.state;
}

List<String> _failures(FlowRunnerState? state, {bool failOnFlaky = false}) =>
    switch (state) {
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
  late UiFlowPace pace;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    wireFanny();
    DemoStartSession.consume();
    pace = _paceFromEnv();
    UiFlowConfig.pace.value = pace;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.captureFailureScreenshots = false;
    UiFlowConfig.stepTimeout = const Duration(seconds: 45);
    // Named screenshots / filmstrip still request PNGs; stub so the fake
    // clock does not hang on real toImage while delays still elapse via pump.
    UiDriver.capturePngOverride = ({required double pixelRatio}) async =>
        Uint8List.fromList(List<int>.generate(32, (i) => i));
    exampleHttp = RecordingClient(
      capture: exampleCurlCapture,
      inner: _jsonPlaceholder(),
    );
    flows = _runnable((await FlowCatalogLoader.load()).flows);
  });

  tearDown(() {
    UiFlowConfig.pace.value = pace;
    UiFlowConfig.demoNarration.value = null;
  });

  testWidgets(
    'Run All catalog under FANNY_PACE',
    (tester) async {
      expect(flows, isNotEmpty, reason: 'catalog shard must include flows');
      final quarantine = _csvEnv('FANNY_GATE_QUARANTINE');
      final failOnFlaky = _envFlag('FANNY_GATE_FAIL_ON_FLAKY');
      final failures = <String>[];

      debugPrint('pace=$pace flows=${flows.map((f) => f.id).join(',')}');

      for (final flow in flows) {
        debugPrint('→ ${flow.id}');
        await tester.pumpWidget(const FannyExampleApp());
        await tester.pump(const Duration(milliseconds: 100));

        final cubit = FlowRunnerCubit();
        addTearDown(cubit.close);
        final state = await _runToEnd(tester, cubit, flow);
        final flowFailures = _failures(state, failOnFlaky: failOnFlaky);
        if (flowFailures.isEmpty) {
          debugPrint('ok   ${flow.id}');
          continue;
        }
        final line = flowFailures.join('\n       ');
        if (quarantine.contains(flow.id)) {
          debugPrint('QUAR ${flow.id}\n       $line');
        } else {
          debugPrint('FAIL ${flow.id}\n       $line');
          failures.addAll(flowFailures);
        }
      }

      expect(
        failures,
        isEmpty,
        reason: 'pace=$pace failures:\n${failures.join('\n')}',
      );
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
