import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mid-run Tools → Pace switches must not wedge the flow.
///
/// Clearing the ghost cue on Fast (or ghost Off) used to leave `hold.repeat`
/// running; the overlay follow loop then scheduled post-frame work forever and
/// the run never continued — especially on Mobile Safari.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowConfig.captureFailureScreenshots = false;
    UiFlowConfig.demoLoop = false;
    UiDriver.resume();
    UiDriver.onHighlight = null;
    UiDriver.onGhostCue = null;
    UiDriver.onHighlightDone = null;
    UiDriver.onGhostCueDone = null;
  });

  tearDown(() {
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.captureFailureScreenshots = true;
    UiDriver.resume();
    UiDriver.onHighlight = null;
    UiDriver.onGhostCue = null;
    UiDriver.onHighlightDone = null;
    UiDriver.onGhostCueDone = null;
  });

  testWidgets(
    'clearing a long-press ghost cue stops hold.repeat follow frames',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.demo;

      final cue = ValueNotifier<UiGhostCue?>(
        UiGhostCue.point(
          kind: UiGhostKind.longPress,
          targetRect: () => const Rect.fromLTWH(40, 60, 48, 48),
          hold: const Duration(milliseconds: 800),
        ),
      );
      final dismissing = ValueNotifier(false);
      addTearDown(() {
        cue.dispose();
        dismissing.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UiFlowGhostOverlay(cue: cue, dismissing: dismissing),
          ),
        ),
      );
      await tester.pump();
      // Let the hold.repeat + follow loop arm.
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Tools → Pace → Fast: launcher nulls the cue (ghostFingerActive false).
      cue.value = null;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));

      // Follow loop must end — leftover hold.repeat used to schedule forever.
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'cleared cue must not leave perpetual post-frame work',
      );
    },
  );

  testWidgets(
    'pace watch dismisses ghost the way the launcher does',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      UiFlowConfig.showGhostFinger.value = true;

      final cue = ValueNotifier<UiGhostCue?>(
        UiGhostCue.point(
          kind: UiGhostKind.longPress,
          targetRect: () => const Rect.fromLTWH(10, 10, 40, 40),
          hold: const Duration(milliseconds: 600),
        ),
      );
      final dismissing = ValueNotifier(false);
      addTearDown(() {
        cue.dispose();
        dismissing.dispose();
      });

      void sync() {
        if (!UiFlowConfig.ghostFingerActive) {
          cue.value = null;
          dismissing.value = true;
        }
      }

      UiFlowConfig.pace.addListener(sync);
      addTearDown(() => UiFlowConfig.pace.removeListener(sync));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UiFlowGhostOverlay(cue: cue, dismissing: dismissing),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      UiFlowConfig.pace.value = UiFlowPace.fast;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(cue.value, isNull);
      expect(dismissing.value, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  group('mid-run Tools → Pace still finishes the flow', () {
    Future<void> runSwitch({
      required WidgetTester tester,
      required UiFlowPace from,
      required UiFlowPace to,
    }) async {
      final hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.clear();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      FlowHandlerRegistry.instance.register(
        'test.ok',
        (_) async => <String, dynamic>{'ok': true},
      );
      addTearDown(() {
        if (!hold.isCompleted) hold.complete(const <String, dynamic>{});
        FlowHandlerRegistry.instance.clear();
      });

      const flow = FlowDefinition(
        id: 'pace_switch',
        name: 'Pace switch',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(id: 'hold', name: 'Hold', action: 'test.hold', params: {}),
          FlowStep(id: 'ok', name: 'Ok', action: 'test.ok', params: {}),
        ],
      );

      UiFlowConfig.pace.value = from;
      final cubit = FlowRunnerCubit();
      addTearDown(cubit.close);

      // Completer must be created inside the testWidgets zone (not setUp).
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

      UiFlowConfig.pace.value = to;
      await tester.pump();

      hold.complete(const <String, dynamic>{});
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        final s = cubit.state;
        if (s is FlowRunnerStateFlowCompleted || s is FlowRunnerStateError) {
          break;
        }
      }

      expect(
        cubit.state,
        isA<FlowRunnerStateFlowCompleted>(),
        reason: '$from → $to left state=${cubit.state.runtimeType}',
      );
    }

    testWidgets('Demo → Fast', (tester) async {
      await runSwitch(
        tester: tester,
        from: UiFlowPace.demo,
        to: UiFlowPace.fast,
      );
    });

    testWidgets('Demo → Follow', (tester) async {
      await runSwitch(
        tester: tester,
        from: UiFlowPace.demo,
        to: UiFlowPace.follow,
      );
    });

    testWidgets('Follow → Fast', (tester) async {
      await runSwitch(
        tester: tester,
        from: UiFlowPace.follow,
        to: UiFlowPace.fast,
      );
    });

    testWidgets('Fast → Follow', (tester) async {
      await runSwitch(
        tester: tester,
        from: UiFlowPace.fast,
        to: UiFlowPace.follow,
      );
    });

    testWidgets('Follow → Demo', (tester) async {
      await runSwitch(
        tester: tester,
        from: UiFlowPace.follow,
        to: UiFlowPace.demo,
      );
    });
  });

  testWidgets(
    'Demo → Fast mid ui.longPress with overlays still completes',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowConfig.captureFailureScreenshots = false;

      final ghostCue = ValueNotifier<UiGhostCue?>(null);
      final ghostDismissing = ValueNotifier(false);
      addTearDown(() {
        ghostCue.dispose();
        ghostDismissing.dispose();
      });

      // Mirror launcher ghost config watch (dismiss, not bare null).
      void sync() {
        if (!UiFlowConfig.ghostFingerActive) {
          ghostCue.value = null;
          ghostDismissing.value = true;
        }
      }

      UiFlowConfig.pace.addListener(sync);
      addTearDown(() => UiFlowConfig.pace.removeListener(sync));

      final highlightStarted = Completer<void>();
      final releaseHighlight = Completer<void>();

      UiDriver.onGhostCue = (cue) async {
        ghostDismissing.value = false;
        ghostCue.value = cue;
      };
      UiDriver.onGhostCueDone = () {
        ghostCue.value = null;
        ghostDismissing.value = true;
      };
      UiDriver.onHighlight = (_) async {
        if (!highlightStarted.isCompleted) highlightStarted.complete();
        await Future<void>.delayed(UiFlowConfig.highlightLeadIn);
        await releaseHighlight.future;
      };
      UiDriver.onHighlightDone = () {};

      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FannyCaptureHost(
            child: Scaffold(
              body: Stack(
                children: [
                  Center(
                    child: GestureDetector(
                      key: const ValueKey('hold_me'),
                      onLongPress: () => pressed = true,
                      child: const SizedBox(
                        width: 80,
                        height: 80,
                        child: ColoredBox(color: Color(0xFF2266AA)),
                      ),
                    ),
                  ),
                  UiFlowGhostOverlay(
                    cue: ghostCue,
                    dismissing: ghostDismissing,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final action = UiDriver.longPress({'key': 'hold_me'});

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (highlightStarted.isCompleted) break;
      }
      expect(highlightStarted.isCompleted, isTrue);

      // Mid-gesture Tools → Fast.
      UiFlowConfig.pace.value = UiFlowPace.fast;
      await tester.pump();
      releaseHighlight.complete();

      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final result = await action;
      expect(result['status'], 'ok');
      expect(pressed, isTrue);
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'pace flip must not leave perpetual overlay frames',
      );
    },
  );
}
