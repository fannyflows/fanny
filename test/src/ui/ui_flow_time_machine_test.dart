import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal valid 1×1 PNG.
final _pngA = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
  0x00, 0x00, 0x03, 0x00, 0x01, 0x00, 0x05, 0xFE, 0x02, 0xFE, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Second 1×1 PNG (black) so Before/After are distinct byte lists.
final _pngB = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0x60, 0x00, 0x00, 0x00,
  0x02, 0x00, 0x01, 0xE2, 0x21, 0xBC, 0x33, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

const _flow = FlowDefinition(
  id: 'tm_demo',
  name: 'Time Machine demo',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'one', name: 'First', action: 'test.ok', params: {}),
    FlowStep(id: 'two', name: 'Second', action: 'ui.tap', params: {}),
    FlowStep(id: 'three', name: 'Third', action: 'test.ok', params: {}),
  ],
);

const _hudFlow = FlowDefinition(
  id: 'hud_tm',
  name: 'HUD TM',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'only', name: 'Only', action: 'test.ok', params: {}),
  ],
);

void main() {
  setUp(() {
    FlowHandlerRegistry.instance.clear();
    FlowHandlerRegistry.instance.register(
      'test.ok',
      (_) async => <String, dynamic>{},
    );
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  tearDown(() {
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  testWidgets('Time Machine overlay scrubs steps and toggles Before/After', (
    tester,
  ) async {
    var selected = 1;
    var frame = TimeMachineFrameKind.after;
    final steps = [
      StepResult(
        rawResult: const {},
        extracted: const {},
        outcome: StepOutcome.success,
        duration: const Duration(milliseconds: 12),
        screenshot: _pngA,
        beforeScreenshot: _pngB,
        curlCommands: const ['curl -X GET https://example.test/a'],
      ),
      const StepResult(
        rawResult: {},
        extracted: {},
        outcome: StepOutcome.failed,
        duration: Duration(milliseconds: 40),
        errorMessage: 'boom',
        targetRect: {
          'left': 10,
          'top': 20,
          'width': 40,
          'height': 16,
          'screenWidth': 390,
          'screenHeight': 844,
        },
      ),
      StepResult(
        rawResult: const {},
        extracted: const {},
        outcome: StepOutcome.skipped,
        duration: const Duration(milliseconds: 1),
        screenshot: _pngA,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return UiFlowTimeMachineOverlay(
                flow: _flow,
                completedSteps: steps,
                selectedIndex: selected,
                frameKind: frame,
                onSelectStep: (i) => setState(() {
                  selected = i;
                  frame = TimeMachineFrameKind.after;
                }),
                onFrameKindChanged: (kind) => setState(() => frame = kind),
                onExit: () {},
                stage: const Size(390, 844),
                padding: EdgeInsets.zero,
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(UiFlowTimeMachineOverlay.panelKey), findsOneWidget);
    expect(find.byKey(UiFlowTimeMachineOverlay.timelineKey), findsOneWidget);
    expect(find.text('boom'), findsOneWidget);
    expect(find.textContaining('no pixel frame'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('uiFlowTimeMachineStep_0')));
    await tester.pump();
    expect(selected, 0);
    expect(find.byKey(UiFlowTimeMachineOverlay.beforeAfterKey), findsOneWidget);
    expect(find.textContaining('curl -X GET'), findsOneWidget);

    await tester.tap(find.text('Before'));
    await tester.pump();
    expect(frame, TimeMachineFrameKind.before);

    await tester.tap(find.byKey(UiFlowTimeMachineOverlay.nextKey));
    await tester.pump();
    expect(selected, 1);
  });

  testWidgets('targetRect fallback renders when no pixels exist', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UiFlowTimeMachineOverlay(
            flow: _flow,
            completedSteps: const [
              StepResult(
                rawResult: {},
                extracted: {},
                outcome: StepOutcome.failed,
                errorMessage: 'miss',
                targetRect: {
                  'left': 40,
                  'top': 80,
                  'width': 100,
                  'height': 24,
                  'screenWidth': 390,
                  'screenHeight': 844,
                },
              ),
            ],
            selectedIndex: 0,
            frameKind: TimeMachineFrameKind.after,
            onSelectStep: (_) {},
            onFrameKindChanged: (_) {},
            onExit: () {},
            stage: const Size(390, 844),
            padding: EdgeInsets.zero,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(UiFlowTimeMachineOverlay.projectionKey), findsOneWidget);
    expect(find.textContaining('no pixel frame'), findsOneWidget);
    expect(find.text('miss'), findsOneWidget);
  });

  testWidgets('HUD Time Machine is mutually exclusive with Inspect and X-Ray', (
    tester,
  ) async {
    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Center(
                child: ElevatedButton(
                  key: const ValueKey('okBtn'),
                  onPressed: () {},
                  child: const Text('OK'),
                ),
              ),
              Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => UiFlowHud(
                      cubit: cubit,
                      flow: _hudFlow,
                      onStop: () {},
                      onClose: () {},
                      onOpenFannyFlow: () {},
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final run = cubit.runFlow(_hudFlow);
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 2)) {
      if (cubit.state is FlowRunnerStateFlowCompleted ||
          cubit.state is FlowRunnerStateError) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await run;
    await tester.pump();

    expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsOneWidget);
    await tester.tap(find.byKey(UiFlowHud.timeMachineToggleKey));
    await tester.pump();
    expect(find.byKey(UiFlowTimeMachineOverlay.panelKey), findsOneWidget);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(UiFlowHud.inspectToggleKey));
    await tester.pump();
    expect(find.byKey(UiFlowTimeMachineOverlay.panelKey), findsNothing);
    expect(find.byKey(UiFlowFinderInspectorOverlay.panelKey), findsOneWidget);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(UiFlowHud.a11yXrayToggleKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(UiFlowFinderInspectorOverlay.panelKey), findsNothing);
    expect(find.byKey(UiFlowA11yXrayOverlay.panelKey), findsOneWidget);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(UiFlowHud.timeMachineToggleKey));
    await tester.pump();
    expect(find.byKey(UiFlowA11yXrayOverlay.panelKey), findsNothing);
    expect(find.byKey(UiFlowTimeMachineOverlay.panelKey), findsOneWidget);
  });
}
