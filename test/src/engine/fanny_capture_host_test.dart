import 'dart:convert';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _pngHeader(Uint8List bytes) {
  expect(bytes.length, greaterThan(8));
  expect(bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  return bytes;
}

void main() {
  tearDown(() {
    UiDriver.capturePngOverride = null;
    UiDriver.clearCaptureBoundaries();
    UiDriver.resetRunState();
    FannyNamedScreenshots.clear();
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = true;
  });

  testWidgets('FannyCaptureHost registers a release-safe boundary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: SizedBox(
            width: 120,
            height: 80,
            child: ColoredBox(color: Color(0xFF112233)),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(FannyCaptureHost.hostKey), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);

    UiFlowConfig.pace.value = UiFlowPace.follow;
    final png = await tester.runAsync(() async {
      return UiDriver.captureStepSnapshot();
    });
    expect(png, isNotNull);
    expect(png!.screenshot, isNotNull);
    _pngHeader(png.screenshot!);
  });

  testWidgets('custom boundaryKey is registered and used for capture', (
    tester,
  ) async {
    final key = GlobalKey(debugLabel: 'hostOwnedBoundary');
    await tester.pumpWidget(
      MaterialApp(
        home: FannyCaptureHost(
          boundaryKey: key,
          child: const SizedBox(
            width: 64,
            height: 48,
            child: ColoredBox(color: Color(0xFF334455)),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(key.currentContext, isNotNull);
    expect(
      key.currentContext!.findRenderObject(),
      isA<RenderRepaintBoundary>(),
    );

    UiFlowConfig.pace.value = UiFlowPace.follow;
    final shot = await tester.runAsync(() => UiDriver.captureStepSnapshot());
    expect(shot?.screenshot, isNotNull);
    _pngHeader(shot!.screenshot!);
  });

  testWidgets('enabled: false skips the capture boundary', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          enabled: false,
          child: SizedBox(
            width: 40,
            height: 40,
            child: ColoredBox(color: Color(0xFF00AA00)),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(FannyCaptureHost.hostKey), findsOneWidget);
    final host = tester.widget<KeyedSubtree>(
      find.byKey(FannyCaptureHost.hostKey),
    );
    expect(host.child, isA<SizedBox>());
    expect(
      find.descendant(
        of: find.byKey(FannyCaptureHost.hostKey),
        matching: find.byType(RepaintBoundary),
      ),
      findsNothing,
    );
  });

  testWidgets('unmounted boundary keys are skipped without throwing', (
    tester,
  ) async {
    final orphan = GlobalKey(debugLabel: 'neverMounted');
    UiDriver.registerCaptureBoundary(orphan);

    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: SizedBox(
            width: 50,
            height: 50,
            child: ColoredBox(color: Color(0xFFABCDEF)),
          ),
        ),
      ),
    );
    await tester.pump();

    // Orphan is topmost but unusable; active host underneath still captures.
    UiFlowConfig.pace.value = UiFlowPace.follow;
    final shot = await tester.runAsync(() => UiDriver.captureStepSnapshot());
    expect(shot?.screenshot, isNotNull);
    _pngHeader(shot!.screenshot!);
  });

  testWidgets('zero-size topmost boundary is skipped for an older host', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            FannyCaptureHost(
              child: SizedBox(
                width: 80,
                height: 60,
                child: ColoredBox(color: Color(0xFF556677)),
              ),
            ),
            // Built after the usable host, so it is topmost but unusable.
            FannyCaptureHost(child: SizedBox.shrink()),
          ],
        ),
      ),
    );
    await tester.pump();

    UiFlowConfig.pace.value = UiFlowPace.follow;
    final shot = await tester.runAsync(() => UiDriver.captureStepSnapshot());
    expect(shot?.screenshot, isNotNull);
    _pngHeader(shot!.screenshot!);
  });

  testWidgets('ui.screenshot captures PNG bytes via the boundary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: SizedBox(
            width: 90,
            height: 70,
            child: ColoredBox(color: Color(0xFF221100)),
          ),
        ),
      ),
    );
    await tester.pump();

    final result = await tester.runAsync(
      () => UiDriver.screenshot({
        'name': 'boundary-shot',
        'caption': 'From RepaintBoundary',
        'pixelRatio': 1.0,
      }),
    );
    expect(result?['status'], 'ok');
    expect(result?['name'], 'boundary-shot');
    final named = FannyNamedScreenshots.byName('boundary-shot');
    expect(named, isNotNull);
    _pngHeader(named!.bytes);
    expect(named.caption, 'From RepaintBoundary');
  });

  testWidgets(
    'step-by-step guide embeds PNG bytes captured from the boundary',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FannyCaptureHost(
            child: SizedBox(
              width: 100,
              height: 80,
              child: ColoredBox(color: Color(0xFF102030)),
            ),
          ),
        ),
      );
      await tester.pump();

      UiFlowConfig.pace.value = UiFlowPace.follow;
      final snapshot = await tester.runAsync(
        () => UiDriver.captureStepSnapshot(),
      );
      expect(snapshot?.screenshot, isNotNull);
      final png = _pngHeader(snapshot!.screenshot!);

      const flow = FlowDefinition(
        id: 'guide_from_boundary',
        name: 'Guide from boundary',
        layer: FlowLayer.ui,
        steps: [
          FlowStep(
            id: 'frame',
            name: 'Captured frame',
            action: 'ui.waitFor',
            params: {},
          ),
        ],
      );
      final run = FlowRunnerState.flowCompleted(
        flow: flow,
        completedSteps: [
          StepResult(
            rawResult: const {},
            extracted: const {},
            screenshot: png,
            targetRect: const {
              'left': 0,
              'top': 0,
              'width': 100,
              'height': 80,
              'screenWidth': 100,
              'screenHeight': 80,
            },
          ),
        ],
      );

      final markdown = FlowStepGuide.markdownForRun(flow, run);
      final html = FlowStepGuide.htmlForRun(flow, run);
      expect(markdown, isNotNull);
      expect(html, isNotNull);
      expect(markdown, contains('data:image/png;base64,${base64Encode(png)}'));
      expect(html, contains('data:image/png;base64,${base64Encode(png)}'));
      expect(html, contains('class="target"'));
    },
  );

  test('capturePngOverride wins over boundary and debugLayer', () async {
    final fake = Uint8List.fromList([1, 2, 3, 4, 5]);
    UiDriver.capturePngOverride = ({required double pixelRatio}) async => fake;
    UiFlowConfig.pace.value = UiFlowPace.follow;

    final snapshot = await UiDriver.captureStepSnapshot();
    expect(snapshot.screenshot, same(fake));
  });

  test('captureStepSnapshot is after-only (no before pair)', () async {
    final before = Uint8List.fromList([9, 9, 9]);
    final after = Uint8List.fromList([8, 8, 8]);
    UiDriver.debugPlantBeforeScreenshot(before);
    UiDriver.capturePngOverride = ({required double pixelRatio}) async => after;
    UiFlowConfig.pace.value = UiFlowPace.follow;

    final snapshot = await UiDriver.captureStepSnapshot();
    expect(snapshot.screenshot, same(after));
    expect(snapshot.beforeScreenshot, isNull);
  });

  test('Fast pace still captures a success frame for Time Machine', () async {
    UiFlowConfig.pace.value = UiFlowPace.fast;
    final fake = Uint8List.fromList([1, 2, 3]);
    UiDriver.capturePngOverride = ({required double pixelRatio}) async => fake;
    final snapshot = await UiDriver.captureStepSnapshot();
    expect(snapshot.screenshot, same(fake));
    expect(snapshot.beforeScreenshot, isNull);
  });

  test('Demo pace skips success frames', () async {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiDriver.capturePngOverride = ({required double pixelRatio}) async =>
        Uint8List.fromList([1]);
    final snapshot = await UiDriver.captureStepSnapshot();
    expect(snapshot.screenshot, isNull);
  });

  testWidgets('nested FannyCaptureHost prefers the topmost boundary', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FannyCaptureHost(
          child: FannyCaptureHost(
            child: SizedBox(
              width: 40,
              height: 40,
              child: ColoredBox(color: Color(0xFF00FF00)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(FannyCaptureHost.hostKey), findsWidgets);

    UiFlowConfig.pace.value = UiFlowPace.follow;
    final shot = await tester.runAsync(() => UiDriver.captureStepSnapshot());
    expect(shot?.screenshot, isNotNull);
    _pngHeader(shot!.screenshot!);
  });
}
