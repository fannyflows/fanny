import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

const _flowA = FlowDefinition(
  id: 'checkout',
  name: 'Checkout',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'open', name: 'Open cart', action: 'ui.tap', params: {}),
    FlowStep(id: 'retry', name: 'Retry sync', action: 'ui.tap', params: {}),
    FlowStep(id: 'pay', name: 'Tap pay', action: 'ui.tap', params: {}),
  ],
);

const _flowB = FlowDefinition(
  id: 'smoke',
  name: 'Smoke',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'check', name: 'Check home', action: 'ui.waitFor', params: {}),
    FlowStep(id: 'skip', name: 'Skipped step', action: 'ui.tap', params: {}),
  ],
);

StepResult _step(
  StepOutcome outcome, {
  Duration duration = const Duration(milliseconds: 200),
  String? errorMessage,
}) {
  return StepResult(
    rawResult: const {},
    extracted: const {},
    outcome: outcome,
    duration: duration,
    errorMessage: errorMessage,
  );
}

void main() {
  group('FlowJunitReport', () {
    test('forRun returns null on idle state', () {
      expect(
        FlowJunitReport.forRun(_flowA, const FlowRunnerState.idle()),
        isNull,
      );
    });

    test('forBatch returns null when all runs are idle', () {
      expect(
        FlowJunitReport.forBatch({
          _flowA: const FlowRunnerState.idle(),
          _flowB: const FlowRunnerState.idle(),
        }),
        isNull,
      );
    });

    test('reflects flaky steps with property and flakyFailure', () {
      final state = FlowRunnerState.flowCompleted(
        flow: _flowA,
        completedSteps: [
          _step(StepOutcome.success, duration: const Duration(milliseconds: 100)),
          _step(
            StepOutcome.flaky,
            duration: const Duration(milliseconds: 400),
            errorMessage: 'first attempt timed out',
          ),
          _step(StepOutcome.success, duration: const Duration(milliseconds: 100)),
        ],
      );

      final xml = FlowJunitReport.forRun(_flowA, state);
      expect(xml, isNotNull);
      expect(
        xml,
        contains(
          '<testsuites tests="3" failures="0" errors="0" skipped="0" '
          'time="0.600">',
        ),
      );
      expect(
        xml,
        contains(
          '<testsuite name="Checkout" tests="3" failures="0" errors="0" '
          'skipped="0" time="0.600">',
        ),
      );
      expect(xml, contains('<property name="flaky" value="true"/>'));
      expect(
        xml,
        contains('<flakyFailure message="first attempt timed out"/>'),
      );
    });

    test('forBatch consolidates multiple flows into one testsuites doc', () {
      final stateA = FlowRunnerState.error(
        flow: _flowA,
        failedStepIndex: 2,
        errorMessage: 'pay failed',
        completedSteps: [
          _step(StepOutcome.success, duration: const Duration(milliseconds: 100)),
          _step(StepOutcome.flaky, duration: const Duration(milliseconds: 150)),
          _step(
            StepOutcome.failed,
            duration: const Duration(milliseconds: 250),
            errorMessage: 'pay failed',
          ),
        ],
      );
      final stateB = FlowRunnerState.flowCompleted(
        flow: _flowB,
        completedSteps: [
          _step(
            StepOutcome.blocked,
            duration: const Duration(milliseconds: 300),
            errorMessage: 'missing key',
          ),
          _step(StepOutcome.skipped, duration: Duration.zero),
        ],
      );

      final xml = FlowJunitReport.forBatch({
        _flowA: stateA,
        _flowB: stateB,
      });
      expect(xml, isNotNull);
      expect(
        xml,
        contains(
          '<testsuites tests="5" failures="1" errors="1" skipped="1" '
          'time="0.800">',
        ),
      );
      expect(xml, contains('<testsuite name="Checkout"'));
      expect(xml, contains('<testsuite name="Smoke"'));
      expect(xml, contains('<failure message="pay failed"/>'));
      expect(xml, contains('<error message="missing key"/>'));
      expect(xml, contains('<skipped/>'));
      expect(
        xml,
        contains('<flakyFailure message="passed after retry"/>'),
      );
    });
  });
}
