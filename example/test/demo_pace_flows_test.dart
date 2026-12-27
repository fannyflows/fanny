@TestOn('vm')
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fanny_example/app/app.dart';
import 'package:fanny_example/app/app_navigator.dart';
import 'package:fanny_example/data/recording_client.dart';
import 'package:fanny_example/features/demo/demo_start.dart';
import 'package:fanny_example/main.dart';

/// Demo-pace regression: guided_tour and job_checklist must finish with the
/// lower-third subtitle mounted. A hanging filmstrip `toImage` used to freeze
/// the tap cue mid-screen on Mobile Safari.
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

Future<FlowRunnerState?> _runDemoFlow(
  WidgetTester tester,
  FlowDefinition flow, {
  Duration budget = const Duration(seconds: 120),
}) async {
  await tester.pumpWidget(const FannyExampleApp());
  await tester.pump(const Duration(milliseconds: 100));

  final overlay = appNavigatorKey.currentState?.overlay;
  expect(overlay, isNotNull, reason: 'app navigator Overlay must be ready');

  final cubit = FlowRunnerCubit();
  late OverlayEntry hudEntry;
  hudEntry = OverlayEntry(
    builder: (_) => UiFlowHud(
      cubit: cubit,
      flow: flow,
      onStop: cubit.stop,
      onClose: () {},
      onOpenFannyFlow: () {},
    ),
  );
  overlay!.insert(hudEntry);
  addTearDown(() {
    if (hudEntry.mounted) hudEntry.remove();
    cubit.close();
  });

  Object? crash;
  final run = cubit.runFlow(flow).catchError((Object e) => crash = e);
  final clock = Stopwatch()..start();
  const tick = Duration(milliseconds: 50);
  var sawNarration = false;
  var terminal = false;
  while (clock.elapsed < budget) {
    await tester.pump(tick);
    final state = cubit.state;
    if (state is FlowRunnerStateRunning) {
      expect(
        UiFlowConfig.demoNarration.value,
        isNotNull,
        reason: 'demoNarration must be set during a running Demo step',
      );
      if (find.byKey(UiFlowDemoNarration.bandKey).evaluate().isNotEmpty) {
        sawNarration = true;
      }
    }
    if (state is FlowRunnerStateFlowCompleted ||
        state is FlowRunnerStateError) {
      terminal = true;
      break;
    }
  }
  if (!terminal) {
    debugPrint(
      '  (no terminal state for ${flow.id} after ${budget.inSeconds}s; '
      'state=${cubit.state.runtimeType})',
    );
    return null;
  }
  await run;
  if (crash != null) fail('${flow.id} threw outside the runner: $crash');
  expect(
    sawNarration,
    isTrue,
    reason: 'Demo subtitle band must appear at least once during ${flow.id}',
  );
  return cubit.state;
}

void main() {
  late List<FlowDefinition> flows;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    wireFanny();
    DemoStartSession.consume();
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.captureFailureScreenshots = false;
    // Named ui.screenshot steps still capture; stub so the fake clock does
    // not wedge on real toImage.
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async =>
            Uint8List.fromList(List<int>.generate(32, (i) => i));
    exampleHttp = RecordingClient(
      capture: exampleCurlCapture,
      inner: _jsonPlaceholder(),
    );
    flows = (await FlowCatalogLoader.load()).flows;
  });

  tearDown(() {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiFlowConfig.demoNarration.value = null;
  });

  testWidgets('guided_tour finishes in Demo pace with narration', (
    tester,
  ) async {
    final flow = flows.firstWhere((f) => f.id == 'guided_tour');
    final state = await _runDemoFlow(tester, flow);
    expect(
      state,
      isA<FlowRunnerStateFlowCompleted>(),
      reason: 'guided_tour must finish in Demo pace',
    );
    final completed =
        (state as FlowRunnerStateFlowCompleted).completedSteps;
    expect(
      completed.any((s) => s.outcome == StepOutcome.failed),
      isFalse,
      reason: completed
          .where((s) => s.outcome == StepOutcome.failed)
          .map((s) => s.errorMessage)
          .join('\n'),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('job_checklist finishes in Demo pace with narration', (
    tester,
  ) async {
    final flow = flows.firstWhere((f) => f.id == 'job_checklist');
    final state = await _runDemoFlow(tester, flow);
    expect(
      state,
      isA<FlowRunnerStateFlowCompleted>(),
      reason: 'job_checklist must finish in Demo pace',
    );
    final completed =
        (state as FlowRunnerStateFlowCompleted).completedSteps;
    expect(
      completed.any((s) => s.outcome == StepOutcome.failed),
      isFalse,
      reason: completed
          .where((s) => s.outcome == StepOutcome.failed)
          .map((s) => s.errorMessage)
          .join('\n'),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
