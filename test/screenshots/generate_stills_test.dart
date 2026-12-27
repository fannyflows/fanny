@TestOn('vm')
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _holdFlow = FlowDefinition(
  id: 'shot_hold',
  name: 'Finish job',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'hold', name: 'Open Board', action: 'test.hold', params: {}),
  ],
);

const _passFlow = FlowDefinition(
  id: 'shot_pass',
  name: 'Finish job',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'ok', name: 'Mark done', action: 'test.ok', params: {}),
  ],
);

const _failFlow = FlowDefinition(
  id: 'shot_fail',
  name: 'Finish job',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'boom', name: 'Tap Done', action: 'test.boom', params: {}),
  ],
);

const _tmFlow = FlowDefinition(
  id: 'shot_tm',
  name: 'Finish job',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(id: 'one', name: 'Sign in', action: 'test.ok', params: {}),
    FlowStep(id: 'two', name: 'Open Board', action: 'ui.tap', params: {}),
    FlowStep(id: 'three', name: 'Mark done', action: 'test.ok', params: {}),
  ],
);

const _repair = SelectorRepair(
  finder: 'key',
  previousValue: 'saveBtn',
  replacement: 'saveButton',
  candidateKey: 'saveButton',
  score: 0.9,
  signals: ['similar-key'],
);

const _repairStep = FlowStep(
  id: 'save',
  name: 'Save changes',
  action: 'ui.tap',
  params: {'key': 'saveBtn', 'timeoutSeconds': 0},
);

const _repairFlow = FlowDefinition(
  id: 'shot_repair',
  name: 'Checkout',
  layer: FlowLayer.ui,
  steps: [_repairStep],
);

void main() {
  late Completer<Map<String, dynamic>> hold;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadScreenshotFonts();
  });

  setUp(() {
    hold = Completer<Map<String, dynamic>>();
    FlowHandlerRegistry.instance.clear();
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
    FlowHandlerRegistry.instance.register(
      'test.ok',
      (_) async => <String, dynamic>{},
    );
    FlowHandlerRegistry.instance.register(
      'test.boom',
      (_) async => throw StateError('Could not find key=doneBtn'),
    );
    // Fast pace keeps stills free of Follow lead-in timers / ghost overlays.
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowConfig.captureFailureScreenshots = false;
  });

  tearDown(() {
    if (!hold.isCompleted) {
      hold.complete(const <String, dynamic>{});
    }
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowConfig.exportRunFile = null;
    UiFlowConfig.leaveRunnerShell = null;
    FannyAssets.extraCatalog = null;
    FlowCatalog.replace(const []);
    FlowRunArchive.clear();
    FlowSessionOverrides.clear();
  });

  Future<void> pumpResultsPanel(
    WidgetTester tester, {
    required FlowDefinition flow,
    required FlowRunnerState state,
    Future<void> Function(int)? onApplySelectorRepair,
    Future<void> Function(int)? onApplySelectorRepairAndRerun,
  }) async {
    prepareScreenshotView(tester);
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureBoundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: FannyPalette.chromeFor(Brightness.dark).copyWith(
            textTheme: ThemeData(brightness: Brightness.dark).textTheme.apply(
              fontFamily: 'Roboto',
            ),
          ),
          home: MediaQuery(
            data: const MediaQueryData(
              size: screenshotLogicalSize,
              devicePixelRatio: screenshotPixelRatio,
              platformBrightness: Brightness.dark,
              padding: EdgeInsets.only(top: 47, bottom: 34),
            ),
            child: Scaffold(
              body: FlowExecutionPanel(
                flow: flow,
                state: state,
                compact: true,
                onBack: () {},
                onRun: () {},
                onStop: () {},
                onRerunFrom: (_) {},
                onApplySelectorRepair: onApplySelectorRepair,
                onApplySelectorRepairAndRerun: onApplySelectorRepairAndRerun,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
  }

  Future<FlowRunnerCubit> mountHud(
    WidgetTester tester, {
    required FlowDefinition flow,
    Widget? underlay,
    Future<void> Function()? onRerun,
  }) async {
    final cubit = FlowRunnerCubit();
    prepareScreenshotView(tester);
    // RepaintBoundary wraps MaterialApp so root-navigator menus
    // (PopupMenu) are inside the capture, not above it.
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureBoundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            fontFamily: 'Roboto',
            useMaterial3: true,
          ),
          home: MediaQuery(
            data: const MediaQueryData(
              size: screenshotLogicalSize,
              devicePixelRatio: screenshotPixelRatio,
              padding: EdgeInsets.only(top: 47, bottom: 34),
            ),
            child: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  fieldDeskUnderlay(child: underlay),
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
    while (watch.elapsed < const Duration(seconds: 3)) {
      if (cubit.state is FlowRunnerStateFlowCompleted ||
          cubit.state is FlowRunnerStateError) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump();
  }

  /// Unmount the HUD before closing [cubit] so ListenableBuilder never
  /// rebuilds against a disposed notifier.
  Future<void> unmountHud(
    WidgetTester tester,
    FlowRunnerCubit cubit,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await cubit.close();
  }

  Future<void> openTools(WidgetTester tester) async {
    await tester.tap(find.byKey(UiFlowHud.toolsMenuKey));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'generate HUD still PNGs for README and doc/',
    (tester) async {
      // --- Running ---
      var cubit = await mountHud(tester, flow: _holdFlow);
      unawaited(cubit.runFlow(_holdFlow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await writePng(tester, 'hud-running', await capturePng(tester),
          crop: ShotCrop.hudBar);
      if (!hold.isCompleted) hold.complete(const {});
      await unmountHud(tester, cubit);

      // --- Tools panel ---
      hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      cubit = await mountHud(tester, flow: _holdFlow);
      unawaited(cubit.runFlow(_holdFlow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await openTools(tester);
      expect(find.byKey(UiFlowHud.inspectToggleKey), findsOneWidget);
      expect(find.byKey(UiFlowHud.ghostFingerKey), findsOneWidget);
      await writePng(tester, 'hud-tools', await capturePng(tester),
          crop: ShotCrop.hudTools);
      if (!hold.isCompleted) hold.complete(const {});
      await unmountHud(tester, cubit);

      // --- Finished ---
      cubit = await mountHud(
        tester,
        flow: _passFlow,
        onRerun: () async {},
      );
      final passRun = cubit.runFlow(_passFlow);
      await waitForTerminal(tester, cubit);
      await passRun;
      await tester.pump();
      await writePng(tester, 'hud-finished', await capturePng(tester),
          crop: ShotCrop.hudBar);
      await unmountHud(tester, cubit);

      // --- Error + More menu ---
      cubit = await mountHud(
        tester,
        flow: _failFlow,
        onRerun: () async {},
      );
      final failRun = cubit.runFlow(_failFlow);
      await waitForTerminal(tester, cubit);
      await failRun;
      await tester.pump();
      expect(find.byTooltip('More actions'), findsOneWidget);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Copy failure report'), findsOneWidget);
      await writePng(tester, 'hud-error-more', await capturePng(tester),
          crop: ShotCrop.hudMore);
      await unmountHud(tester, cubit);

      // --- Accessibility X-Ray ---
      hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      cubit = await mountHud(
        tester,
        flow: _holdFlow,
        underlay: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                key: const ValueKey('okBtn'),
                onPressed: () {},
                child: const Text('Save job'),
              ),
              const SizedBox(height: 16),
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
      );
      unawaited(cubit.runFlow(_holdFlow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await openTools(tester);
      await tester.tap(find.byKey(UiFlowHud.a11yXrayToggleKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(UiFlowA11yXrayOverlay.panelKey), findsOneWidget);
      await writePng(tester, 'a11y-xray', await capturePng(tester),
          crop: ShotCrop.a11yXray);
      if (!hold.isCompleted) hold.complete(const {});
      await unmountHud(tester, cubit);

      // --- Finder inspector ---
      hold = Completer<Map<String, dynamic>>();
      FlowHandlerRegistry.instance.register('test.hold', (_) => hold.future);
      cubit = await mountHud(
        tester,
        flow: _holdFlow,
        underlay: Center(
          child: FilledButton(
            key: const ValueKey('targetBtn'),
            onPressed: () {},
            child: const Text('Done'),
          ),
        ),
      );
      unawaited(cubit.runFlow(_holdFlow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await openTools(tester);
      await tester.tap(find.byKey(UiFlowHud.inspectToggleKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final target = tester.getCenter(find.byKey(const ValueKey('targetBtn')));
      await tester.tapAt(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        find.byKey(UiFlowFinderInspectorOverlay.panelKey),
        findsOneWidget,
      );
      await writePng(tester, 'finder-inspector', await capturePng(tester),
          crop: ShotCrop.finder);
      if (!hold.isCompleted) hold.complete(const {});
      await unmountHud(tester, cubit);

      // --- View results: Time Machine, step list, Cucumber export ---
      UiFlowConfig.exportRunFile = (fileName, bytes) async {};

      final afterPng = solidPng(
        const Color(0xFF1A1A1A),
        width: 390,
        height: 844,
      );
      final beforePng = solidPng(
        const Color(0xFF1E3A5F),
        width: 390,
        height: 844,
      );
      final completed = [
        StepResult(
          rawResult: const {},
          extracted: const {},
          outcome: StepOutcome.success,
          duration: const Duration(milliseconds: 220),
          screenshot: afterPng,
          beforeScreenshot: beforePng,
        ),
        StepResult(
          rawResult: const {},
          extracted: const {},
          outcome: StepOutcome.failed,
          duration: const Duration(milliseconds: 410),
          errorMessage: 'Could not find key=doneBtn',
          screenshot: afterPng,
          beforeScreenshot: beforePng,
          targetRect: const {
            'left': 24,
            'top': 180,
            'width': 120,
            'height': 40,
            'screenWidth': 390,
            'screenHeight': 844,
          },
        ),
        const StepResult(
          rawResult: {},
          extracted: {},
          outcome: StepOutcome.skipped,
          duration: Duration(milliseconds: 1),
        ),
      ];
      final tmState = FlowRunnerState.error(
        flow: _tmFlow,
        failedStepIndex: 1,
        errorMessage: 'Could not find key=doneBtn',
        completedSteps: completed,
      );

      await pumpResultsPanel(tester, flow: _tmFlow, state: tmState);
      expect(find.byKey(UiFlowTimeMachineOverlay.panelKey), findsOneWidget);
      if (find.text('After').evaluate().isNotEmpty) {
        await tester.tap(find.text('After'));
        await tester.pump();
      }
      await writePng(tester, 'time-machine', await capturePng(tester),
          crop: ShotCrop.timeMachine);
      if (find.text('Before').evaluate().isNotEmpty) {
        await tester.tap(find.text('Before'));
        await tester.pump();
        await writePng(tester, 'time-machine-before', await capturePng(tester),
          crop: ShotCrop.timeMachine);
      }

      // Exit Time Machine → step list with success / failed / skipped.
      await tester.tap(find.byKey(UiFlowTimeMachineOverlay.exitKey));
      await tester.pumpAndSettle();
      expect(find.byType(FlowStepList), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Open Board'), findsOneWidget);
      await writePng(tester, 'view-results-steps', await capturePng(tester),
          crop: ShotCrop.viewResults);

      // Export / Copy menu with Cucumber (needs exportRunFile hook).
      expect(find.byTooltip('Export / Copy'), findsOneWidget);
      await tester.tap(find.byTooltip('Export / Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Cucumber'), findsOneWidget);
      expect(find.text('JSON'), findsOneWidget);
      await writePng(tester, 'cucumber-export', await capturePng(tester),
          crop: ShotCrop.cucumberExport);
      UiFlowConfig.exportRunFile = null;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // --- Selector repair (failure detail + suggestion) ---
      const failedRepair = StepResult(
        rawResult: {},
        extracted: {},
        outcome: StepOutcome.failed,
        duration: Duration(milliseconds: 380),
        errorMessage: 'ui.tap key=saveBtn: exists=0',
        selectorRepair: _repair,
        visibleKeys: ['saveButton', 'cancelButton'],
      );
      final repairState = FlowRunnerState.error(
        flow: _repairFlow,
        failedStepIndex: 0,
        errorMessage: failedRepair.errorMessage!,
        completedSteps: const [failedRepair],
      );

      prepareScreenshotView(tester);
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureBoundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: FannyPalette.chromeFor(Brightness.dark).copyWith(
              textTheme: ThemeData(brightness: Brightness.dark).textTheme.apply(
                fontFamily: 'Roboto',
              ),
            ),
            home: MediaQuery(
              data: const MediaQueryData(
                size: screenshotLogicalSize,
                devicePixelRatio: screenshotPixelRatio,
                platformBrightness: Brightness.dark,
                padding: EdgeInsets.only(top: 47, bottom: 34),
              ),
              child: Scaffold(
                backgroundColor:
                    FannyPalette.forBrightness(Brightness.dark).paper,
                body: SafeArea(
                  child: FlowStepDetailPanel(
                    step: _repairStep,
                    stepIndex: 0,
                    state: repairState,
                    onRerunFrom: (_) {},
                    onApplySelectorRepair: (_) async {},
                    onApplySelectorRepairAndRerun: (_) async {},
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Suggested repair'), findsOneWidget);
      expect(find.text('Apply & rerun'), findsOneWidget);
      await writePng(tester, 'selector-repair', await capturePng(tester),
          crop: ShotCrop.selectorRepair);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // --- Flow catalog / launcher ---
      FannyAssets.extraCatalog = () async => jsonEncode({
            'flows': [
              {
                'id': 'finish_job',
                'name': 'Finish job',
                'domain': 'board',
                'layer': 'ui',
                'steps': [
                  {
                    'id': 'open',
                    'name': 'Open Board',
                    'action': 'ui.tap',
                    'params': {'key': 'boardTab'},
                  },
                ],
              },
              {
                'id': 'login_missing',
                'name': 'Login missing fields',
                'domain': 'auth',
                'layer': 'ui',
                'steps': [
                  {
                    'id': 'submit',
                    'name': 'Submit empty',
                    'action': 'ui.tap',
                    'params': {'key': 'signInButton'},
                  },
                ],
              },
              {
                'id': 'cucumber_failure_demo',
                'name': 'Cucumber screenshots (fails on purpose)',
                'domain': 'quality',
                'layer': 'ui',
                'excludeFromRunAll': true,
                'steps': [
                  {
                    'id': 'boom',
                    'name': 'Miss a key',
                    'action': 'ui.tap',
                    'params': {'key': 'missingKey'},
                  },
                ],
              },
            ],
          });
      UiFlowConfig.leaveRunnerShell = (_) async {};

      prepareScreenshotView(tester);
      await tester.pumpWidget(
        RepaintBoundary(
          key: captureBoundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: FannyPalette.chromeFor(Brightness.dark).copyWith(
              textTheme: ThemeData(brightness: Brightness.dark).textTheme.apply(
                fontFamily: 'Roboto',
              ),
            ),
            home: const MediaQuery(
              data: MediaQueryData(
                size: screenshotLogicalSize,
                devicePixelRatio: screenshotPixelRatio,
                platformBrightness: Brightness.dark,
                padding: EdgeInsets.only(top: 47, bottom: 34),
              ),
              child: FlowRunnerPage(),
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Finish job').evaluate().isNotEmpty) break;
      }
      expect(find.text('Finish job'), findsOneWidget);
      expect(find.text('Fanny'), findsOneWidget);
      await writePng(tester, 'flow-catalog', await capturePng(tester),
          crop: ShotCrop.flowCatalog);

      FannyAssets.extraCatalog = null;
      UiFlowConfig.leaveRunnerShell = null;
      FlowCatalog.replace(const []);
      FlowRunArchive.clear();
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
