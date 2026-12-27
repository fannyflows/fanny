import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    UiDriver.capturePngOverride = null;
    UiDriver.clearCaptureBoundaries();
    UiDriver.resetRunState();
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
    expect(png.screenshot!.length, greaterThan(32));
  });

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
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => fake;
    final snapshot = await UiDriver.captureStepSnapshot();
    expect(snapshot.screenshot, same(fake));
    expect(snapshot.beforeScreenshot, isNull);
  });

  test('Demo pace skips success frames', () async {
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async => Uint8List.fromList([1]);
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
  });
}
