import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

const _flow = FlowDefinition(
  id: 'sign_in',
  name: 'Sign in',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'enter_password',
      name: 'Enter password',
      action: 'ui.enterText',
      params: {'key': 'passwordField'},
    ),
  ],
);

void main() {
  setUp(FannySecrets.clear);
  tearDown(FannySecrets.clear);

  test('JSON, JUnit, failure and cucumber reports redact secrets', () {
    FannySecrets.register('super-secret-token');
    final state = FlowRunnerState.flowCompleted(
      flow: _flow,
      completedSteps: [
        StepResult(
          rawResult: const {'status': 'ok'},
          extracted: const {},
          resolvedParams: const {
            'key': 'passwordField',
            'text': 'super-secret-token',
          },
          curlCommands: const [
            "curl -X POST 'https://api.test/login' "
                "--data 'token=super-secret-token'",
          ],
          outcome: StepOutcome.failed,
          errorMessage: 'Rejected token=super-secret-token',
          duration: const Duration(milliseconds: 10),
          appLogs: const ['printed super-secret-token'],
          appErrors: const ['crash super-secret-token'],
        ),
      ],
    );

    final json = FlowRunReport.forRun(_flow, state)!;
    final junit = FlowJunitReport.forRun(_flow, state)!;
    final failure = FlowFailureReport.forRun(_flow, state)!;
    final cucumber = FlowCucumberReport.forRun(_flow, state)!;
    final batch = FlowBatchReport.forBatch({_flow: state}, running: false);

    for (final report in [json, junit, failure, cucumber, batch]) {
      expect(report, isNot(contains('super-secret-token')));
      expect(report, contains(FannySecrets.redacted));
    }
  });

  test('extracted password-like vars are registered automatically', () {
    final context = FlowExecutionContext();
    context.addResult(
      const StepResult(
        rawResult: {'password': 'auto-secret-value'},
        extracted: {'password': 'auto-secret-value'},
      ),
    );

    expect(FannySecrets.mask('auto-secret-value'), FannySecrets.redacted);
  });
}
