import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FlowHandlerRegistry.instance.clear();
    UiDriver.resume();
    UiDriver.ensureDemoClearsPause();
    UiDriver.synthesizingPointers = false;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.demoNarration.value = null;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowLauncher.demoBatchRunning.value = false;
  });

  tearDown(() {
    FlowHandlerRegistry.instance.clear();
    UiDriver.resume();
    UiDriver.synthesizingPointers = false;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.demoNarration.value = null;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowLauncher.demoBatchRunning.value = false;
  });

  group('Demo pacing config', () {
    test('dwell and type interval are zero outside Demo', () {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      expect(UiFlowConfig.actionDwell, Duration.zero);
      expect(UiFlowConfig.typeCharInterval, Duration.zero);
      expect(
        UiFlowConfig.ensureVisibleDuration,
        const Duration(milliseconds: 200),
      );

      UiFlowConfig.pace.value = UiFlowPace.fast;
      expect(UiFlowConfig.actionDwell, Duration.zero);
      expect(UiFlowConfig.typeCharInterval, Duration.zero);
      expect(UiFlowConfig.ensureVisibleDuration, Duration.zero);
    });

    test('Demo enables dwell, typing interval, and smooth scroll', () {
      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(UiFlowConfig.isDemo, isTrue);
      expect(UiFlowConfig.isFast, isFalse);
      expect(UiFlowConfig.actionDwell, greaterThan(Duration.zero));
      expect(UiFlowConfig.typeCharInterval, greaterThan(Duration.zero));
      expect(
        UiFlowConfig.ensureVisibleDuration,
        greaterThan(const Duration(milliseconds: 200)),
      );
      expect(UiFlowConfig.ghostFingerActive, isTrue);
      // Demo skips success filmstrip frames so a wedged web toImage cannot
      // freeze the tap cue mid-screen.
      expect(UiFlowConfig.captureSuccessScreenshots, isFalse);
    });

    test('switching to Demo clears a HUD pause gate', () {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      UiDriver.pause();
      expect(UiDriver.isPaused.value, isTrue);

      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(UiDriver.isPaused.value, isFalse);
      expect(UiFlowConfig.isDemo, isTrue);
    });

    test('Demo pace rejects pause so the run cannot step-gate', () {
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiDriver.pause();
      expect(UiDriver.isPaused.value, isFalse);
    });

    test('paused wait unblocks when pace becomes Demo', () async {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      UiDriver.pause();
      expect(UiDriver.isPaused.value, isTrue);

      final hold = Completer<Map<String, dynamic>>();
      var sawUnpaused = false;
      FlowHandlerRegistry.instance.register('test.hold', (_) async {
        // Mirrors UiDriver waits that park on the pause gate.
        while (UiDriver.isPaused.value) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        sawUnpaused = true;
        return hold.future;
      });

      final cubit = FlowRunnerCubit();
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
        cubit.close();
      });

      final run = cubit.runFlow(
        const FlowDefinition(
          id: 'paused-then-demo',
          name: 'Paused then Demo',
          layer: FlowLayer.ui,
          steps: [
            FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
          ],
        ),
      );

      // Pace flip clears the gate; the handler loop must exit.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(UiDriver.isPaused.value, isFalse);

      hold.complete(const <String, dynamic>{});
      await run.timeout(const Duration(seconds: 2));
      expect(sawUnpaused, isTrue);
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    });

    test('Follow and Fast capture success frames; Demo skips them', () {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      expect(UiFlowConfig.captureSuccessScreenshots, isTrue);
      UiFlowConfig.pace.value = UiFlowPace.fast;
      expect(UiFlowConfig.captureSuccessScreenshots, isTrue);
      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(UiFlowConfig.captureSuccessScreenshots, isFalse);
    });

    test('Demo applies a step ceiling when stepTimeout is unset', () {
      UiFlowConfig.stepTimeout = null;
      UiFlowConfig.pace.value = UiFlowPace.demo;
      const step = FlowStep(id: 'a', name: 'A', action: 'test.ok', params: {});
      expect(FlowRunnerCubit.deadlineFor(step), UiFlowConfig.demoStepTimeout);

      UiFlowConfig.pace.value = UiFlowPace.follow;
      expect(FlowRunnerCubit.deadlineFor(step), isNull);

      UiFlowConfig.stepTimeout = const Duration(seconds: 12);
      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(FlowRunnerCubit.deadlineFor(step), const Duration(seconds: 12));
      UiFlowConfig.stepTimeout = null;
    });

    test('Demo step watchdog fails a wedged handler', () async {
      FlowHandlerRegistry.instance.register(
        'test.hang',
        (_) => Completer<Map<String, dynamic>>().future,
      );
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowConfig.stepTimeout = const Duration(milliseconds: 120);

      const flow = FlowDefinition(
        id: 'hang',
        name: 'Hang',
        steps: [
          FlowStep(id: 'stuck', name: 'Stuck', action: 'test.hang', params: {}),
          FlowStep(id: 'after', name: 'After', action: 'test.ok', params: {}),
        ],
      );
      FlowHandlerRegistry.instance.register(
        'test.ok',
        (_) async => <String, dynamic>{'ok': true},
      );

      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await cubit.runFlow(flow);

      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      final completed =
          (cubit.state as FlowRunnerStateFlowCompleted).completedSteps;
      expect(completed.first.outcome, StepOutcome.failed);
      expect(completed.first.errorMessage, contains('did not return'));
      expect(completed[1].outcome, StepOutcome.success);
      UiFlowConfig.stepTimeout = null;
    });

    test('Demo ghost finger stays on when Follow toggle is off', () {
      UiFlowConfig.showGhostFinger.value = false;
      UiFlowConfig.pace.value = UiFlowPace.demo;
      expect(UiFlowConfig.ghostFingerActive, isTrue);

      UiFlowConfig.pace.value = UiFlowPace.follow;
      expect(UiFlowConfig.ghostFingerActive, isFalse);
    });
  });

  group('Demo narration caption', () {
    test('prefers caption, then name, then action', () {
      expect(
        StepPresentation.demoNarration(
          const FlowStep(
            id: 'a',
            name: 'Open board',
            caption: 'Here’s the board',
            action: 'ui.tap',
            params: {},
          ),
        ),
        'Here’s the board',
      );
      expect(
        StepPresentation.demoNarration(
          const FlowStep(
            id: 'b',
            name: 'Open board',
            action: 'ui.tap',
            params: {},
          ),
        ),
        'Open board',
      );
      expect(
        StepPresentation.demoNarration(
          const FlowStep(id: 'c', name: '  ', action: 'ui.tap', params: {}),
        ),
        'ui.tap',
      );
    });

    test('Follow liveCaption ignores caption field', () {
      const step = FlowStep(
        id: 'a',
        name: 'Open board',
        caption: 'Here’s the board',
        action: 'ui.tap',
        params: {},
      );
      expect(
        StepPresentation.liveCaption(step: step, stepIndex: 0, stepTotal: 1),
        'Step 1/1 · Open board',
      );
    });
  });

  group('Demo failure handling', () {
    const flow = FlowDefinition(
      id: 'demo_fail',
      name: 'Demo fail',
      steps: [
        FlowStep(
          id: 'boom',
          name: 'Boom',
          caption: 'This will fail',
          action: 'test.boom',
          params: {},
        ),
        FlowStep(id: 'after', name: 'After', action: 'test.ok', params: {}),
      ],
    );

    test('Demo skips a failing step quietly and continues', () async {
      FlowHandlerRegistry.instance.register(
        'test.boom',
        (_) async => throw StateError('boom'),
      );
      FlowHandlerRegistry.instance.register(
        'test.ok',
        (_) async => <String, dynamic>{'ok': true},
      );
      UiFlowConfig.pace.value = UiFlowPace.demo;

      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await cubit.runFlow(flow);

      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      final completed =
          (cubit.state as FlowRunnerStateFlowCompleted).completedSteps;
      expect(completed, hasLength(2));
      expect(completed[0].outcome, StepOutcome.failed);
      expect(completed[0].errorMessage, contains('boom'));
      expect(completed[1].outcome, StepOutcome.success);
      expect(UiFlowConfig.demoNarration.value, isNull);
    });

    test('Follow still surfaces a red failure', () async {
      FlowHandlerRegistry.instance.register(
        'test.boom',
        (_) async => throw StateError('boom'),
      );
      FlowHandlerRegistry.instance.register(
        'test.ok',
        (_) async => <String, dynamic>{},
      );
      UiFlowConfig.pace.value = UiFlowPace.follow;

      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await cubit.runFlow(flow);

      expect(cubit.state, isA<FlowRunnerStateError>());
      final error = cubit.state as FlowRunnerStateError;
      expect(error.failedStepIndex, 0);
      expect(error.completedSteps.first.outcome, StepOutcome.failed);
      // Remaining steps are drained as skipped after a hard halt.
      expect(
        error.completedSteps.where((s) => s.outcome == StepOutcome.skipped),
        isNotEmpty,
      );
    });
  });

  group('Demo loop', () {
    test('demoLoop restarts until stop', () async {
      late FlowRunnerCubit cubit;
      var runs = 0;
      FlowHandlerRegistry.instance.register('test.ok', (_) async {
        runs++;
        if (runs >= 3) cubit.stop();
        return <String, dynamic>{};
      });
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowConfig.demoLoop = true;

      const loopFlow = FlowDefinition(
        id: 'loop',
        name: 'Loop',
        steps: [FlowStep(id: 'ok', name: 'Ok', action: 'test.ok', params: {})],
      );

      cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await cubit.runFlow(loopFlow);

      expect(runs, greaterThanOrEqualTo(3));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    });

    test('demoLoop restarts after a quiet failure', () async {
      late FlowRunnerCubit cubit;
      var attempts = 0;
      FlowHandlerRegistry.instance.register('test.boom', (_) async {
        attempts++;
        if (attempts >= 3) cubit.stop();
        throw StateError('boom');
      });
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowConfig.demoLoop = true;

      const failFlow = FlowDefinition(
        id: 'fail_loop',
        name: 'Fail loop',
        steps: [
          FlowStep(id: 'boom', name: 'Boom', action: 'test.boom', params: {}),
        ],
      );

      cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await cubit.runFlow(failFlow);
      expect(attempts, greaterThanOrEqualTo(3));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      final completed =
          (cubit.state as FlowRunnerStateFlowCompleted).completedSteps;
      expect(completed.any((s) => s.outcome == StepOutcome.failed), isTrue);
    });
  });

  group('Demo HUD', () {
    testWidgets('Tools pace row includes Demo next to Follow and Fast', (
      tester,
    ) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: const FlowDefinition(
                      id: 'hold',
                      name: 'Hold',
                      layer: FlowLayer.ui,
                      steps: [
                        FlowStep(
                          id: 'hold',
                          name: 'Hold',
                          action: 'test.hold',
                          params: {},
                        ),
                      ],
                    ),
                    onStop: () {},
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(
        cubit.runFlow(
          const FlowDefinition(
            id: 'hold',
            name: 'Hold',
            layer: FlowLayer.ui,
            steps: [
              FlowStep(
                id: 'hold',
                name: 'Hold',
                action: 'test.hold',
                params: {},
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
      await tester.pumpAndSettle();

      expect(find.byKey(UiFlowHud.paceFollowKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.paceFastKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.paceDemoKey), findsOneWidget);

      await tester.tap(find.byKey(UiFlowHud.paceDemoKey));
      await tester.pumpAndSettle();
      expect(UiFlowConfig.pace.value, UiFlowPace.demo);
    });

    testWidgets('Demo run hides HUD chrome and shows narration', (
      tester,
    ) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'narrate',
        name: 'Narrate',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'hold',
            name: 'Hold step',
            caption: 'Watch this',
            action: 'test.hold',
            params: {},
          ),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: cubit.stop,
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(cubit.state, isA<FlowRunnerStateRunning>());
      expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);
      expect(find.byKey(UiFlowDemoNarration.bandKey), findsOneWidget);
      expect(find.text('Watch this'), findsOneWidget);
      expect(UiFlowConfig.demoNarration.value, 'Watch this');

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
      expect(find.text('Watch this'), findsNothing);
    });

    testWidgets('Demo stop strip long-press stops the run', (tester) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'stop_me',
        name: 'Stop me',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'hold',
            name: 'Hold',
            caption: 'Long-press the top to stop',
            action: 'test.hold',
            params: {},
          ),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      var stopped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: () {
                      stopped = true;
                      cubit.stop();
                    },
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);
      expect(find.byKey(UiFlowDemoNarration.bandKey), findsOneWidget);

      await tester.longPress(find.byKey(UiFlowHud.demoStopStripKey));
      await tester.pump();
      expect(stopped, isTrue);
      expect(cubit.isStopRequested, isTrue);

      // Stop is cooperative: unblock the hanging step so the runner can drain.
      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    });

    testWidgets('Demo Escape key stops the run', (tester) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'escape_me',
        name: 'Escape me',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: cubit.stop,
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cubit.isStopRequested, isTrue);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    });

    testWidgets(
      'Demo batch keeps HUD chrome hidden between flows and after stop',
      (tester) async {
        final holds = <Completer<Map<String, dynamic>>>[];
        FlowHandlerRegistry.instance.register('test.hold', (_) {
          final hold = Completer<Map<String, dynamic>>();
          holds.add(hold);
          return hold.future;
        });
        addTearDown(() {
          for (final hold in holds) {
            if (!hold.isCompleted) {
              hold.complete(const <String, dynamic>{});
            }
          }
        });

        const flowA = FlowDefinition(
          id: 'batch_a',
          name: 'Batch A',
          layer: FlowLayer.ui,
          steps: [
            FlowStep(
              id: 'hold_a',
              name: 'Hold A',
              caption: 'First flow',
              action: 'test.hold',
              params: {},
            ),
          ],
        );
        const flowB = FlowDefinition(
          id: 'batch_b',
          name: 'Batch B',
          layer: FlowLayer.ui,
          steps: [
            FlowStep(
              id: 'hold_b',
              name: 'Hold B',
              caption: 'Second flow',
              action: 'test.hold',
              params: {},
            ),
          ],
        );

        UiFlowConfig.pace.value = UiFlowPace.demo;
        UiFlowLauncher.demoBatchRunning.value = true;
        final cubit = FlowRunnerCubit();
        addTearDown(cubit.close);
        var stopCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => UiFlowHud(
                      cubit: cubit,
                      flow: flowA,
                      batchIndex: 0,
                      batchTotal: 2,
                      batchPassed: 0,
                      onStop: () {
                        stopCalls++;
                        cubit.stop();
                      },
                      onClose: () {},
                      onOpenFannyFlow: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        unawaited(cubit.runFlow(flowA));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        expect(cubit.state, isA<FlowRunnerStateRunning>());
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);
        expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);

        holds.first.complete(const <String, dynamic>{});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        // Gap between flows: cubit finished, Demo batch still active.
        expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);
        expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);
        expect(find.text('First flow'), findsNothing);

        // Extra frames in the gap must not flash the HUD chrome.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);
        expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);

        unawaited(cubit.runFlow(flowB));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        expect(cubit.state, isA<FlowRunnerStateRunning>());
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);
        expect(find.text('Second flow'), findsOneWidget);

        holds.last.complete(const <String, dynamic>{});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);

        // Whole Demo batch ends → chrome returns.
        UiFlowLauncher.demoBatchRunning.value = false;
        await tester.pump();
        expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
        expect(find.byKey(UiFlowHud.demoStopStripKey), findsNothing);
        expect(stopCalls, 0);
      },
    );

    testWidgets('Demo batch Escape stop works in the gap between flows', (
      tester,
    ) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'gap_stop',
        name: 'Gap stop',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowLauncher.demoBatchRunning.value = true;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      var stopped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    batchIndex: 0,
                    batchTotal: 2,
                    onStop: () {
                      stopped = true;
                      cubit.stop();
                    },
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.toolsMenuKey), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(stopped, isTrue);

      UiFlowLauncher.demoBatchRunning.value = false;
      await tester.pump();
      expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.demoStopStripKey), findsNothing);
    });

    testWidgets('Demo start hint shows once then hides', (tester) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'hint_me',
        name: 'Hint me',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: cubit.stop,
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(find.byKey(UiFlowHud.demoStartHintKey), findsOneWidget);
      expect(find.text('Tap the screen to show controls'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    });

    testWidgets(
      'Demo stop pill appears on user tap, not driver taps, and passes through',
      (tester) async {
        final hold = Completer<Map<String, dynamic>>();
        FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
        addTearDown(() {
          if (!hold.isCompleted) {
            hold.complete(const <String, dynamic>{});
          }
        });

        const flow = FlowDefinition(
          id: 'pill_me',
          name: 'Pill me',
          layer: FlowLayer.ui,
          steps: [
            FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
          ],
        );

        UiFlowConfig.pace.value = UiFlowPace.demo;
        final cubit = FlowRunnerCubit();
        addTearDown(cubit.close);
        var appTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => Center(
                      child: ElevatedButton(
                        key: const Key('appUnderDemo'),
                        onPressed: () => appTapped = true,
                        child: const Text('App'),
                      ),
                    ),
                  ),
                  OverlayEntry(
                    builder: (_) => UiFlowHud(
                      cubit: cubit,
                      flow: flow,
                      onStop: cubit.stop,
                      onClose: () {},
                      onOpenFannyFlow: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        unawaited(cubit.runFlow(flow));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        expect(cubit.state, isA<FlowRunnerStateRunning>());
        expect(find.byKey(UiFlowHud.demoStopPillKey), findsNothing);

        // Synthetic driver pointer must not reveal the pill.
        UiDriver.synthesizingPointers = true;
        await tester.tap(find.byKey(const Key('appUnderDemo')));
        await tester.pump();
        UiDriver.synthesizingPointers = false;
        expect(find.byKey(UiFlowHud.demoStopPillKey), findsNothing);
        expect(appTapped, isTrue);
        expect(cubit.state, isA<FlowRunnerStateRunning>());
        expect(cubit.isStopRequested, isFalse);

        appTapped = false;
        await tester.tap(find.byKey(const Key('appUnderDemo')));
        await tester.pump();
        expect(find.byKey(UiFlowHud.demoStopPillKey), findsOneWidget);
        expect(find.text('Stop demo'), findsOneWidget);
        expect(appTapped, isTrue);
        expect(cubit.state, isA<FlowRunnerStateRunning>());
        expect(cubit.isStopRequested, isFalse);

        hold.complete(const <String, dynamic>{});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
      },
    );

    testWidgets('Demo stop pill auto-hides after a few seconds', (
      tester,
    ) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'pill_hide',
        name: 'Pill hide',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: cubit.stop,
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 3500));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsNothing);
      expect(cubit.isStopRequested, isFalse);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    });

    testWidgets('Tapping Demo stop pill stops a single run', (tester) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'pill_stop',
        name: 'Pill stop',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      var stopped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: () {
                      stopped = true;
                      cubit.stop();
                    },
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsOneWidget);

      await tester.tap(find.byKey(UiFlowHud.demoStopPillKey));
      await tester.pump();
      expect(stopped, isTrue);
      expect(cubit.isStopRequested, isTrue);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsNothing);
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);
    });

    testWidgets('Tapping Demo stop pill stops a batch gap', (tester) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'batch_pill_stop',
        name: 'Batch pill stop',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowLauncher.demoBatchRunning.value = true;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      var stopped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    batchIndex: 0,
                    batchTotal: 2,
                    onStop: () {
                      stopped = true;
                      cubit.stop();
                    },
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      await tester.tapAt(const Offset(200, 300));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsOneWidget);

      await tester.tap(find.byKey(UiFlowHud.demoStopPillKey));
      await tester.pump();
      expect(stopped, isTrue);

      UiFlowLauncher.demoBatchRunning.value = false;
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStopPillKey), findsNothing);
      expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    });

    testWidgets('Android back stops Demo without popping the host route', (
      tester,
    ) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      addTearDown(() {
        if (!hold.isCompleted) {
          hold.complete(const <String, dynamic>{});
        }
      });

      const flow = FlowDefinition(
        id: 'back_stop',
        name: 'Back stop',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);
      var stopped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flow,
                    onStop: () {
                      stopped = true;
                      cubit.stop();
                    },
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      unawaited(cubit.runFlow(flow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      final handled = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(handled, isTrue);
      expect(stopped, isTrue);
      expect(cubit.isStopRequested, isTrue);
      expect(find.byType(Scaffold), findsOneWidget);

      hold.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    });

    testWidgets('Demo start hint is not reshown between batch flows', (
      tester,
    ) async {
      final holds = <Completer<Map<String, dynamic>>>[];
      FlowHandlerRegistry.instance.register('test.hold', (_) {
        final hold = Completer<Map<String, dynamic>>();
        holds.add(hold);
        return hold.future;
      });
      addTearDown(() {
        for (final hold in holds) {
          if (!hold.isCompleted) {
            hold.complete(const <String, dynamic>{});
          }
        }
      });

      const flowA = FlowDefinition(
        id: 'hint_batch_a',
        name: 'Hint batch A',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'hold_a',
            name: 'Hold A',
            action: 'test.hold',
            params: {},
          ),
        ],
      );
      const flowB = FlowDefinition(
        id: 'hint_batch_b',
        name: 'Hint batch B',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'hold_b',
            name: 'Hold B',
            action: 'test.hold',
            params: {},
          ),
        ],
      );

      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowLauncher.demoBatchRunning.value = true;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => UiFlowHud(
                    cubit: cubit,
                    flow: flowA,
                    batchIndex: 0,
                    batchTotal: 2,
                    onStop: cubit.stop,
                    onClose: () {},
                    onOpenFannyFlow: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      unawaited(cubit.runFlow(flowA));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      holds.first.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      unawaited(cubit.runFlow(flowB));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(UiFlowHud.demoStartHintKey), findsNothing);

      holds.last.complete(const <String, dynamic>{});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      UiFlowLauncher.demoBatchRunning.value = false;
      await tester.pump();
    });
  });
}
