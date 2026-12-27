import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _drive(
  WidgetTester tester,
  FlowRunnerCubit cubit,
  FlowDefinition flow, {
  Duration budget = const Duration(seconds: 20),
}) async {
  final run = cubit.runFlow(flow);
  final watch = Stopwatch()..start();
  while (watch.elapsed < budget) {
    final state = cubit.state;
    if (state is FlowRunnerStateFlowCompleted ||
        state is FlowRunnerStateError) {
      await run;
      return;
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail(
    'the flow never finished in ${budget.inSeconds}s; it is still '
    '${cubit.state.runtimeType}',
  );
}

void main() {
  setUp(() {
    UiDriver.capturePngOverride = null;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
    FlowHandlerRegistry.instance.clear();
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    FannyNamedScreenshots.clear();
  });

  tearDown(() {
    UiDriver.capturePngOverride = null;
    UiDriver.clearCaptureBoundaries();
    UiDriver.resetRunState();
    FannyNamedScreenshots.clear();
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.captureFailureScreenshots = true;
    UiFlowConfig.resetPace();
  });

  test('ui.screenshot is registered and requires name', () {
    expect(fannyUiActions, contains('ui.screenshot'));
    expect(fannyRequiredParams['ui.screenshot'], {'name'});
    expect(fannyFinderlessActions, contains('ui.screenshot'));
    expect(
      FlowHandlerRegistry.instance.registeredActions,
      contains('ui.screenshot'),
    );
  });

  test('screenshot stores high-res bytes even in Fast pace', () async {
    final fake = Uint8List.fromList(List<int>.generate(64, (i) => i));
    double? seenRatio;
    UiDriver.capturePngOverride = ({required double pixelRatio}) async {
      seenRatio = pixelRatio;
      return fake;
    };

    final result = await UiDriver.screenshot({
      'name': 'demo-board',
      'caption': 'Board after login',
      'pixelRatio': 3.0,
    });

    expect(result['status'], 'ok');
    expect(result['name'], 'demo-board');
    expect(result['caption'], 'Board after login');
    expect(result['bytes'], fake.length);
    expect(result['pixelRatio'], 3.0);
    expect(seenRatio, 3.0);
    expect(FannyNamedScreenshots.byName('demo-board')?.bytes, same(fake));
    expect(
      FannyNamedScreenshots.byName('demo-board')?.caption,
      'Board after login',
    );
  });

  test('screenshot fails without name', () async {
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => Uint8List.fromList([1]);
    await expectLater(
      () => UiDriver.screenshot(const {}),
      throwsA(isA<ArgumentError>()),
    );
    expect(FannyNamedScreenshots.isEmpty, isTrue);
  });

  testWidgets('screenshot with key waits for the widget', (tester) async {
    final fake = Uint8List.fromList([7, 7, 7, 7]);
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => fake;

    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: Scaffold(
            body: ColoredBox(
              key: ValueKey('heroCard'),
              color: Color(0xFF112233),
              child: SizedBox(width: 80, height: 40),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final result = await tester.runAsync(
      () => UiDriver.screenshot({
        'name': 'hero',
        'key': 'heroCard',
      }),
    );

    expect(result?['status'], 'ok');
    expect(result?['key'], 'heroCard');
    expect(FannyNamedScreenshots.byName('hero')?.bytes, same(fake));
  });

  testWidgets('successful screenshot step does not put PNG on StepResult', (
    tester,
  ) async {
    final named = Uint8List.fromList([5, 5, 5]);
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => named;

    const flow = FlowDefinition(
      id: 'shot_flow',
      name: 'Shot',
      layer: FlowLayer.ui,
      steps: [
        FlowStep(
          id: 'shot',
          name: 'Shot',
          action: 'ui.screenshot',
          params: {'name': 'only-named'},
        ),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: SizedBox(width: 40, height: 40),
        ),
      ),
    );
    await tester.pump();

    final cubit = FlowRunnerCubit();
    await _drive(tester, cubit, flow);

    final state = cubit.state;
    expect(state, isA<FlowRunnerStateFlowCompleted>());
    final completed = (state as FlowRunnerStateFlowCompleted).completedSteps;
    expect(completed, hasLength(1));
    expect(completed.single.screenshot, isNull);
    expect(completed.single.beforeScreenshot, isNull);
    expect(completed.single.rawResult['name'], 'only-named');
    expect(FannyNamedScreenshots.byName('only-named')?.bytes, same(named));

    await cubit.close();
  });
}
