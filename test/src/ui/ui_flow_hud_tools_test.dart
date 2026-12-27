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

  Future<void> openTools(WidgetTester tester) async {
    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
  }

  int primaryActionCount() {
    // Icon buttons (including Tools) + optional More menu in the HUD row.
    final icons = find.byType(IconButton).evaluate().length;
    final more = find.byTooltip('More actions').evaluate().length;
    return icons + more;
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

    await openTools(tester);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.a11yXrayToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsNothing);
    expect(find.byKey(UiFlowHud.paceFollowKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.paceFastKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.paceDemoKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.ghostFingerKey), findsOneWidget);
  });

  testWidgets('Finished HUD shows Tools without Time Machine', (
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

    await openTools(tester);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.a11yXrayToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsNothing);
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

    await openTools(tester);
    expect(find.byKey(UiFlowHud.timeMachineToggleKey), findsNothing);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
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

    await openTools(tester);
    final inspectBox = tester.getRect(find.byKey(UiFlowHud.inspectToggleKey));
    final ghostBox = tester.getRect(find.byKey(UiFlowHud.ghostFingerKey));
    final hudBox = tester.getRect(find.byKey(UiFlowHud.toolsMenuKey));
    // Panel sits inside the HUD card width and above the bar (not under it).
    expect(inspectBox.width, lessThanOrEqualTo(280));
    expect(inspectBox.bottom, lessThanOrEqualTo(hudBox.top + 1));
    expect(ghostBox.bottom, lessThanOrEqualTo(hudBox.top + 1));
  });

  testWidgets('Tools panel opens inside HUD and closes on outside tap', (
    tester,
  ) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(UiFlowHud.inspectToggleKey), findsNothing);
    await openTools(tester);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);

    // Outside the HUD card.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsNothing);

    await openTools(tester);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    // Tools again collapses the panel.
    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsNothing);
  });

  testWidgets('Opening Tools collapses the steps panel', (tester) async {
    final cubit = await mountHud(
      tester,
      flow: _holdFlow,
      screen: const Size(800, 900),
    );
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    // Non-compact starts expanded; Hold step name is in the list.
    expect(find.text('Hold'), findsWidgets);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);

    await openTools(tester);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    expect(find.byIcon(Icons.expand_less), findsOneWidget);
  });

  testWidgets('Tools toggles pace and ghost Off/On segments', (tester) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(UiFlowConfig.pace.value, UiFlowPace.fast);

    await openTools(tester);
    await tester.tap(find.byKey(UiFlowHud.paceFollowKey));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.pace.value, UiFlowPace.follow);

    expect(find.byKey(UiFlowHud.ghostFingerKey), findsOneWidget);
    expect(UiFlowConfig.showGhostFinger.value, isTrue);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.showGhostFinger.value, isFalse);
    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.showGhostFinger.value, isTrue);

    // Preferences stay open; modes remain hittable.
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    await tester.tap(find.byKey(UiFlowHud.paceFastKey));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.pace.value, UiFlowPace.fast);

    await tester.tap(find.byKey(UiFlowHud.paceDemoKey));
    await tester.pumpAndSettle();
    expect(UiFlowConfig.pace.value, UiFlowPace.demo);
  });

  testWidgets('Tools → Demo clears a mid-run pause', (tester) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    UiDriver.pause();
    expect(UiDriver.isPaused.value, isTrue);

    await openTools(tester);
    await tester.tap(find.byKey(UiFlowHud.paceDemoKey));
    await tester.pumpAndSettle();

    expect(UiFlowConfig.pace.value, UiFlowPace.demo);
    expect(UiDriver.isPaused.value, isFalse);
  });

  testWidgets('Preference rows share height and segment width', (tester) async {
    final cubit = await mountHud(
      tester,
      flow: _holdFlow,
      screen: const Size(280, 640),
    );
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    await openTools(tester);
    expect(tester.takeException(), isNull);

    final followBox = tester.getRect(find.byKey(UiFlowHud.paceFollowKey));
    final fastBox = tester.getRect(find.byKey(UiFlowHud.paceFastKey));
    final demoBox = tester.getRect(find.byKey(UiFlowHud.paceDemoKey));
    final ghostBox = tester.getRect(find.byKey(UiFlowHud.ghostFingerKey));
    final offBox = tester.getRect(find.text('Off'));
    final onBox = tester.getRect(find.text('On'));

    expect(followBox.width, closeTo(fastBox.width, 0.5));
    expect(demoBox.width, closeTo(fastBox.width, 0.5));
    expect(offBox.width, closeTo(followBox.width, 0.5));
    expect(onBox.width, closeTo(fastBox.width, 0.5));
    expect(ghostBox.width, closeTo(offBox.width + onBox.width, 2));
    expect(ghostBox.height, closeTo(followBox.height, 1));
    expect(ghostBox.right, closeTo(demoBox.right, 1));
  });

  testWidgets('Choosing a mode closes Tools and opens the overlay', (
    tester,
  ) async {
    final cubit = await mountHud(tester, flow: _holdFlow);
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    await openTools(tester);
    await tester.tap(find.byKey(UiFlowHud.inspectToggleKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(UiFlowHud.inspectToggleKey), findsNothing);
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

  testWidgets('Tools panel fits 360px viewport without overflow', (
    tester,
  ) async {
    final cubit = await mountHud(
      tester,
      flow: _holdFlow,
      screen: const Size(360, 640),
    );
    addTearDown(cubit.close);
    unawaited(cubit.runFlow(_holdFlow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    await openTools(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.ghostFingerKey), findsOneWidget);
  });
}
