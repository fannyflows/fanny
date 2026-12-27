import 'dart:async';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiDriver.capturePngOverride = null;
    UiDriver.onGhostCue = null;
    UiDriver.onHighlight = null;
    UiDriver.onHighlightDone = null;
    UiDriver.onGhostCueDone = null;
  });

  testWidgets(
    'Demo tap does not await a hanging filmstrip capture',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.demo;
      UiFlowConfig.captureFailureScreenshots = false;
      expect(UiFlowConfig.captureSuccessScreenshots, isFalse);

      var captureCalls = 0;
      UiDriver.capturePngOverride = ({required double pixelRatio}) async {
        captureCalls++;
        // Never completes — models Mobile Safari toImage hang.
        return Completer<Uint8List?>().future;
      };
      UiDriver.onGhostCue = (_) async {};
      UiDriver.onHighlight = (_) async {};

      await tester.pumpWidget(
        MaterialApp(
          home: FannyCaptureHost(
            child: Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey('target'),
                  onPressed: () {},
                  child: const Text('Go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final tap = UiDriver.tap({'key': 'target'});
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final result = await tap.timeout(const Duration(seconds: 2));
      expect(result['status'], 'ok');
      expect(
        captureCalls,
        0,
        reason: 'Demo must skip before/success filmstrip captures',
      );
    },
  );

  testWidgets(
    'Follow after-step capture survives a hanging toImage via timeout',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.follow;
      UiFlowConfig.captureFailureScreenshots = false;
      expect(UiFlowConfig.captureSuccessScreenshots, isTrue);

      UiDriver.capturePngOverride = ({required double pixelRatio}) {
        return Completer<Uint8List?>().future;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: FannyCaptureHost(
            child: SizedBox(
              width: 40,
              height: 40,
              child: ColoredBox(color: Color(0xFF00AA00)),
            ),
          ),
        ),
      );
      await tester.pump();

      final shot = UiDriver.captureStepSnapshot();
      // Advance past the 3s capture timeout without hanging the test.
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final snapshot = await shot.timeout(const Duration(seconds: 2));
      expect(snapshot.screenshot, isNull);
    },
  );

  testWidgets(
    'Fast after-step capture also times out instead of hanging',
    (tester) async {
      UiFlowConfig.pace.value = UiFlowPace.fast;
      expect(UiFlowConfig.captureSuccessScreenshots, isTrue);
      UiDriver.capturePngOverride = ({required double pixelRatio}) {
        return Completer<Uint8List?>().future;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: FannyCaptureHost(
            child: SizedBox(width: 20, height: 20),
          ),
        ),
      );
      await tester.pump();

      final shot = UiDriver.captureStepSnapshot();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final snapshot = await shot.timeout(const Duration(seconds: 2));
      expect(snapshot.screenshot, isNull);
    },
  );
}
