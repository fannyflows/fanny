import 'package:fanny/fanny.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _flow = FlowDefinition(
  id: 'logs',
  name: 'Logs',
  steps: [FlowStep(id: 'step', name: 'Step', action: 'app.work', params: {})],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FlutterExceptionHandler? previousFlutter;
  late bool Function(Object, StackTrace)? previousPlatform;
  late DebugPrintCallback previousDebugPrint;

  setUp(() {
    previousFlutter = FlutterError.onError;
    previousPlatform = PlatformDispatcher.instance.onError;
    previousDebugPrint = debugPrint;
    FlowHandlerRegistry.instance.clear();
    FannySecrets.clear();
    UiFlowConfig.captureAppLogs = false;
    UiFlowConfig.failOnAppError = false;
  });

  tearDown(() {
    FlutterError.onError = previousFlutter;
    PlatformDispatcher.instance.onError = previousPlatform;
    debugPrint = previousDebugPrint;
    FlowHandlerRegistry.instance.clear();
    FannySecrets.clear();
    UiFlowConfig.captureAppLogs = false;
    UiFlowConfig.failOnAppError = false;
  });

  Future<StepResult> run(Future<Map<String, dynamic>> Function() body) async {
    FlowHandlerRegistry.instance.register('app.work', (_) => body());
    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);
    await cubit.runFlow(_flow);
    final state = cubit.state;
    final steps = switch (state) {
      FlowRunnerStateFlowCompleted(:final completedSteps) => completedSteps,
      FlowRunnerStateError(:final completedSteps) => completedSteps,
      _ => <StepResult>[],
    };
    expect(steps, hasLength(1));
    return steps.single;
  }

  test(
    'print and debugPrint are stored on the step when capture is on',
    () async {
      UiFlowConfig.captureAppLogs = true;
      final result = await run(() async {
        // ignore: avoid_print
        print('printed-line');
        debugPrint('debug-line');
        UiFlowConfig.recordAppLog('host-line');
        return {'status': 'ok'};
      });

      expect(result.outcome, StepOutcome.success);
      expect(
        result.appLogs,
        containsAll(['printed-line', 'debug-line', 'host-line']),
      );
    },
  );

  test('logs are omitted when capture is off', () async {
    final result = await run(() async {
      // ignore: avoid_print
      print('hidden-line');
      return {'status': 'ok'};
    });

    expect(result.appLogs, isEmpty);
    expect(result.appErrors, isEmpty);
  });

  test(
    'uncaught Flutter errors are stored and the host handler still runs',
    () async {
      UiFlowConfig.captureAppLogs = true;
      final hostSaw = <String>[];
      FlutterError.onError = (details) {
        hostSaw.add(details.exceptionAsString());
      };
      final hostHandler = FlutterError.onError;

      final result = await run(() async {
        FlutterError.reportError(
          FlutterErrorDetails(exception: StateError('flutter-boom')),
        );
        return {'status': 'ok'};
      });

      expect(result.outcome, StepOutcome.success);
      expect(result.appErrors.single, contains('flutter-boom'));
      expect(hostSaw.single, contains('flutter-boom'));
      expect(FlutterError.onError, same(hostHandler));
    },
  );

  test(
    'PlatformDispatcher errors keep the host handler and its result',
    () async {
      UiFlowConfig.captureAppLogs = true;
      var hostCalls = 0;
      PlatformDispatcher.instance.onError = (error, stack) {
        hostCalls++;
        return true;
      };
      final hostHandler = PlatformDispatcher.instance.onError;

      final result = await run(() async {
        final handled = PlatformDispatcher.instance.onError!(
          StateError('async-boom'),
          StackTrace.current,
        );
        expect(handled, isTrue);
        return {'status': 'ok'};
      });

      expect(result.appErrors.single, contains('async-boom'));
      expect(hostCalls, 1);
      expect(PlatformDispatcher.instance.onError, same(hostHandler));
    },
  );

  test(
    'failOnAppError fails the step when an uncaught error occurred',
    () async {
      UiFlowConfig.failOnAppError = true;
      FlutterError.onError = (_) {};

      final result = await run(() async {
        FlutterError.reportError(
          FlutterErrorDetails(exception: StateError('must-fail')),
        );
        return {'status': 'ok'};
      });

      expect(result.outcome, StepOutcome.failed);
      expect(result.errorMessage, contains('must-fail'));
      expect(result.appErrors.single, contains('must-fail'));
    },
  );

  test(
    'failOnAppError off keeps a successful step that logged an error',
    () async {
      UiFlowConfig.captureAppLogs = true;
      UiFlowConfig.failOnAppError = false;
      FlutterError.onError = (_) {};

      final result = await run(() async {
        FlutterError.reportError(
          FlutterErrorDetails(exception: StateError('still-ok')),
        );
        return {'status': 'ok'};
      });

      expect(result.outcome, StepOutcome.success);
      expect(result.appErrors.single, contains('still-ok'));
    },
  );

  test('captured logs and errors are masked in results and reports', () async {
    UiFlowConfig.captureAppLogs = true;
    FannySecrets.register('super-secret-token');
    FlutterError.onError = (_) {};

    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);
    FlowHandlerRegistry.instance.register('app.work', (_) async {
      // ignore: avoid_print
      print('token=super-secret-token');
      FlutterError.reportError(
        FlutterErrorDetails(exception: StateError('bad super-secret-token')),
      );
      return {'status': 'ok'};
    });
    await cubit.runFlow(_flow);

    final result =
        (cubit.state as FlowRunnerStateFlowCompleted).completedSteps.single;
    expect(result.appLogs.single, contains(FannySecrets.redacted));
    expect(result.appLogs.single, isNot(contains('super-secret-token')));
    expect(result.appErrors.single, contains(FannySecrets.redacted));
    expect(result.appErrors.single, isNot(contains('super-secret-token')));

    final json = FlowRunReport.forRun(_flow, cubit.state)!;
    final junit = FlowJunitReport.forRun(_flow, cubit.state)!;
    final cucumber = FlowCucumberReport.forRun(_flow, cubit.state)!;
    for (final report in [json, junit, cucumber]) {
      expect(report, isNot(contains('super-secret-token')));
      expect(report, contains(FannySecrets.redacted));
    }
    expect(json, contains('appLogs'));
    expect(junit, contains('<system-out>'));
    expect(cucumber, contains('app-logs.txt'));
  });

  testWidgets('step detail shows captured logs on the result', (tester) async {
    const step = FlowStep(
      id: 'step',
      name: 'Step',
      action: 'app.work',
      params: {},
    );
    const flow = FlowDefinition(id: 'logs', name: 'Logs', steps: [step]);
    const result = StepResult(
      rawResult: {'status': 'ok'},
      extracted: {},
      appLogs: ['printed-line'],
      appErrors: ['flutter-boom'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: FannyPalette.chrome,
        home: Scaffold(
          body: FlowStepDetailPanel(
            step: step,
            stepIndex: 0,
            state: const FlowRunnerState.flowCompleted(
              flow: flow,
              completedSteps: [result],
            ),
            onRerunFrom: (_) {},
            onClose: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('printed-line'), findsOneWidget);
    expect(find.textContaining('flutter-boom'), findsOneWidget);
  });
}
