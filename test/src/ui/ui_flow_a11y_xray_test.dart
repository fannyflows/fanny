import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _flow = FlowDefinition(
  id: 'a11y_demo',
  name: 'A11y demo',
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

void main() {
  late Completer<Map<String, dynamic>> hold;

  setUp(() {
    hold = Completer<Map<String, dynamic>>();
    FlowHandlerRegistry.instance.clear();
    FlowHandlerRegistry.instance.register(
      'test.hold',
      (_) => hold.future,
    );
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  tearDown(() {
    if (!hold.isCompleted) {
      hold.complete(const <String, dynamic>{});
    }
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  Future<FlowRunnerCubit> mountHud(
    WidgetTester tester, {
    Size screen = const Size(390, 844),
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
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      key: const ValueKey('okBtn'),
                      onPressed: () {},
                      child: const Text('OK'),
                    ),
                    IconButton(
                      key: const ValueKey('tinySilent'),
                      iconSize: 12,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 20,
                        height: 20,
                      ),
                      onPressed: () {},
                      icon: const Icon(Icons.star),
                    ),
                  ],
                ),
              ),
              Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => UiFlowHud(
                      cubit: cubit,
                      flow: _flow,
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
    unawaited(cubit.runFlow(_flow));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    return cubit;
  }

  testWidgets(
    'A11y X-Ray toggles, shows counts, rescans, and exits',
    (tester) async {
      final cubit = await mountHud(tester);
      addTearDown(cubit.close);

      expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);
      expect(
        find.byKey(UiFlowA11yXrayOverlay.panelKey),
        findsNothing,
      );

      await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
      await tester.pumpAndSettle();
      expect(find.byKey(UiFlowHud.a11yXrayToggleKey), findsOneWidget);
      await tester.tap(find.byKey(UiFlowHud.a11yXrayToggleKey));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(
        find.byKey(UiFlowA11yXrayOverlay.panelKey),
        findsOneWidget,
      );
      expect(find.byKey(UiFlowA11yXrayOverlay.paintKey), findsOneWidget);
      expect(find.textContaining('A11y X-Ray'), findsOneWidget);
      expect(find.textContaining('Touch'), findsWidgets);

      await tester.tap(find.byKey(UiFlowA11yXrayOverlay.rescanKey));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.byKey(UiFlowA11yXrayOverlay.panelKey),
        findsOneWidget,
      );

      await tester.tap(find.byKey(UiFlowA11yXrayOverlay.exitKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        find.byKey(UiFlowA11yXrayOverlay.panelKey),
        findsNothing,
      );
    },
  );

  testWidgets('Inspect and A11y X-Ray are mutually exclusive', (
    tester,
  ) async {
    final cubit = await mountHud(tester);
    addTearDown(cubit.close);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(UiFlowHud.a11yXrayToggleKey));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(UiFlowA11yXrayOverlay.panelKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.toolsMenuKey), findsOneWidget);

    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
    expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
    await tester.tap(find.byKey(UiFlowHud.inspectToggleKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(UiFlowA11yXrayOverlay.panelKey), findsNothing);
    expect(
      find.byKey(UiFlowFinderInspectorOverlay.panelKey),
      findsOneWidget,
    );
  });
}
