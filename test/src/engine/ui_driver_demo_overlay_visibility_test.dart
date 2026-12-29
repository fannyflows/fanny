import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

/// Demo chrome (narration / stop strip / start hint) must not make a
/// real app key report as covered for `visible: true` waits.
void main() {
  setUp(() {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiFlowConfig.demoNarration.value = 'Wait for the summary';
    UiFlowLauncher.demoBatchRunning.value = false;
  });

  tearDown(() {
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.demoNarration.value = null;
    UiFlowLauncher.demoBatchRunning.value = false;
  });

  testWidgets('jobSummary stays visible under Demo narration and stop chrome', (
    tester,
  ) async {
    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Boiler')),
                  body: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Boiler at 14 Oak St. Access through the yard gate.',
                      key: ValueKey('jobSummary'),
                    ),
                  ),
                ),
              ),
              OverlayEntry(
                builder: (_) => UiFlowHud(
                  cubit: cubit,
                  flow: const FlowDefinition(
                    id: 'vis',
                    name: 'Vis',
                    layer: FlowLayer.ui,
                    steps: [
                      FlowStep(
                        id: 'hold',
                        name: 'Hold',
                        action: 'ui.waitFor',
                        params: {
                          'key': 'jobSummary',
                          'visible': true,
                          'timeoutSeconds': 2,
                        },
                      ),
                    ],
                  ),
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
    // Force Demo chrome path: mark cubit running via demoBatchRunning.
    UiFlowLauncher.demoBatchRunning.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.byKey(const ValueKey('jobSummary')), findsOneWidget);
    expect(find.byKey(UiFlowHud.demoStopStripKey), findsOneWidget);
    expect(find.byKey(UiFlowDemoNarration.bandKey), findsOneWidget);
    expect(find.byKey(UiFlowHud.demoStartHintKey), findsOneWidget);

    expect(
      UiDriver.debugIsHitVisible({'key': 'jobSummary'}),
      isTrue,
      reason: 'Demo chrome must not cover jobSummary for visible waits',
    );
  });
}
