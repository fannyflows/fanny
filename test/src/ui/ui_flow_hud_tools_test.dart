import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _holdFlow = FlowDefinition(
  id: 'hud_tools_hold',
  name: 'HUD tools hold',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'hold',
      name: 'Hold',
      action: 'test.hold',
      params: {},
    ),
  ],
);

const _passFlow = FlowDefinition(
  id: 'hud_tools_pass',
  name: 'HUD tools pass',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'ok',
      name: 'Ok',
      action: 'test.ok',
      params: {},
    ),
  ],
);

const _failFlow = FlowDefinition(
  id: 'hud_tools_fail',
  name: 'HUD tools fail',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'boom',
      name: 'Boom',
      action: 'test.boom',
      params: {},
    ),
  ],
);

void main() {
  late Completer<Map<String, dynamic>> hold;

  setUp(() {
    hold = Completer<Map<String, dynamic>>();
    FlowHandlerRegistry.instance.clear();
    FlowHandlerRegistry.instance.register(
      'test.hold',
      (_) => hold.future,
    );
    FlowHandlerRegistry.instance.register(
      'test.ok',
      (_) async => <String, dynamic>{},
    );
    FlowHandlerRegistry.instance.register(
      'test.boom',
      (_) async => throw StateError('boom'),
    );
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.showGhostFinger.value = true;
  });

  tearDown(() {
    if (!hold.isCompleted) {
      hold.complete(const <String, dynamic>{});
    }
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.showGhostFinger.value = true;
  });

  Future<FlowRunnerCubit> mountHud(
    WidgetTester tester, {
    required FlowDefinition flow,
    Size screen = const Size(390, 844),
    Future<void> Function()? onRerun,
  }) async {
    final cubit = FlowRunnerCubit();
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Center(child: Text('App')),
              Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => UiFlowHud(
                      cubit: cubit,
                      flow: flow,
                      onStop: () {},
                      onClose: () {},
                      onOpenFannyFlow: () {},
                      onRerun: onRerun,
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
    return cubit;
  }

  Future<void> waitForTerminal(
    WidgetTester tester,
    FlowRunnerCubit cubit,
  ) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 2)) {
      if (cubit.state is FlowRunnerStateFlowCompleted ||
          cubit.state is FlowRunnerStateError) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump();
  }

  int primaryActionCount() {
    // Tools + icon buttons + optional More menu in the HUD action row.
    final tools = find.byKey(UiFlowHud.toolsMenuKey).evaluate().length;
    final icons = find.byType(IconButton).evaluate().length;
    final more = find.byTooltip('More actions').evaluate().length;
    return tools + icons + more;
  }

  testWidgets('Running HUD shows Tools, Pause, Stop only', (tester) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsOneWidget);
    expect(find.byTooltip('Retry step'), findsNothing);
    expect(find.byTooltip('Close'), findsNothing);
    expect(primaryActionCount(), 3);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.a11yXrayToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsNothing);
    expect(find.text('Pace: Fast'), findsOneWidget);
    expect(find.textContaining('Ghost finger'), findsOneWidget);
  });

  testWidgets('Finished HUD shows Tools, Rerun, View results, Close', (
    tester,
  ) async {
    final cubit = await mountHud(
      tester,
      flow: _passFlow,
      onRerun: () async {},
    );
    addTearDown(cubit.close);
    final run = cubit.runFlow(_passFlow);
    await waitForTerminal(tester, cubit);
    await run;

    expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    expect(find.byTooltip('Rerun flow from Home'), findsOneWidget);
    expect(find.byTooltip('View results'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsNothing);
    expect(primaryActionCount(), 4);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsOneWidget);
  });

  testWidgets('Error HUD shows Tools, Retry, View results, More', (
    tester,
  ) async {
    final cubit = await mountHud(
      tester,
      flow: _failFlow,
      onRerun: () async {},
    );
    addTearDown(cubit.close);
    final run = cubit.runFlow(_failFlow);
    await waitForTerminal(tester, cubit);
    await run;

    expect(cubit.state, isA<FlowRunnerStateError>());
    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    expect(find.byTooltip('Retry step'), findsOneWidget);
    expect(find.byTooltip('View results'), findsOneWidget);
    expect(find.byTooltip('More actions'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
    expect(primaryActionCount(), 4);

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Rerun flow from Home'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsOneWidget);
  });

  testWidgets('Compact 280px running HUD keeps all three actions visible', (
    tester,
  ) async {
    final cubit = await mountHud(
      tester,
      flow: _holdFlow,
      screen: const Size(280, 640),
    );
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsOneWidget);
    expect(primaryActionCount(), 3);

    final toolsBox = tester.getRect(find.byKey(UiFlowHud.toolsMenuKey));
    final stopBox = tester.getRect(find.byTooltip('Stop'));
    expect(toolsBox.left, greaterThanOrEqualTo(0));
    expect(stopBox.right, lessThanOrEqualTo(280));
  });

  testWidgets('Tools toggles pace and ghost finger', (tester) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(UiFlowConfig.pace.value, UiFlowPace.fast);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pace: Fast'));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.pace.value, UiFlowPace.follow);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.text('Ghost finger: On'), findsOneWidget);
    await tester.tap(find.text('Ghost finger: On'));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.showGhostFinger.value, isFalse);
  });

  testWidgets('Overlay mode keeps Tools and an Exit control', (tester) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(UiFlowHud.inspectToggleKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(
      find.byKey(UiFlowFinderInspectorOverlay.panelKey),
      findsOneWidget,
    );
    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
    expect(find.byTooltip('Exit overlay'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsNothing);
    expect(find.byTooltip('Stop'), findsNothing);

    await tester.tap(find.byTooltip('Exit overlay'));
    await tester.pump();
    expect(
      find.byKey(UiFlowFinderInspectorOverlay.panelKey),
      findsNothing,
    );
  });
}
