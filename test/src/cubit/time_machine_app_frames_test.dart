import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FlowHandlerRegistry.instance.clear();
    UiDriver.capturePngOverride = null;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
  });

  tearDown(() {
    FlowHandlerRegistry.instance.clear();
    UiDriver.capturePngOverride = null;
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  test('Fast pace records an after-frame for app.* host hooks', () async {
    final fake = Uint8List.fromList(List<int>.generate(64, (i) => i));
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => fake;

    FlowHandlerRegistry.instance.register(
      'app.resetBoard',
      (_) async => <String, dynamic>{'status': 'ok'},
    );
    FlowHandlerRegistry.instance.register(
      'app.setLab',
      (_) async => <String, dynamic>{'status': 'ok'},
    );

    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);

    await cubit.runFlow(
      const FlowDefinition(
        id: 'flaky_sync_like',
        name: 'Flaky sync like',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'reset',
            name: 'Reset board',
            action: 'app.resetBoard',
            params: {},
          ),
          FlowStep(
            id: 'lab',
            name: 'Turn flaky sync on',
            action: 'app.setLab',
            params: {'key': 'flakySync', 'value': true},
          ),
        ],
      ),
    );

    final state = cubit.state;
    expect(state, isA<FlowRunnerStateFlowCompleted>());
    final completed =
        (state as FlowRunnerStateFlowCompleted).completedSteps;
    expect(completed, hasLength(2));
    for (var i = 0; i < completed.length; i++) {
      final step = completed[i];
      expect(
        step.screenshot,
        isNotNull,
        reason: 'step $i should carry a Time Machine frame',
      );
      expect(step.screenshot, same(fake));
      expect(step.beforeScreenshot, isNull);
    }
  });

  test('Demo pace leaves app.* steps without success frames', () async {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    var calls = 0;
    UiDriver.capturePngOverride = ({required double pixelRatio}) async {
      calls++;
      return Uint8List.fromList([1]);
    };
    FlowHandlerRegistry.instance.register(
      'app.resetBoard',
      (_) async => <String, dynamic>{'status': 'ok'},
    );

    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);
    await cubit.runFlow(
      const FlowDefinition(
        id: 'demo_app',
        name: 'Demo app',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'reset',
            name: 'Reset',
            action: 'app.resetBoard',
            params: {},
          ),
        ],
      ),
    );

    final state = cubit.state as FlowRunnerStateFlowCompleted;
    expect(state.completedSteps.single.screenshot, isNull);
    expect(calls, 0);
  });
}
