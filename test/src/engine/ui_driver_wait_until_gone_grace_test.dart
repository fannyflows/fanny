import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

Future<T> _awaitWhilePumping<T>(
  WidgetTester tester,
  Future<T> pending, {
  Duration budget = const Duration(seconds: 5),
}) async {
  final watch = Stopwatch()..start();
  Object? error;
  var finished = false;
  late T result;
  pending.then(
    (value) {
      result = value;
      finished = true;
    },
    onError: (Object e, StackTrace st) {
      error = e;
      finished = true;
    },
  );
  while (!finished && watch.elapsed < budget) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!finished) {
    throw TimeoutException('future did not finish in ${budget.inSeconds}s');
  }
  if (error != null) throw error!;
  return result;
}

/// A loader that mounts a moment after the wait starts must not make
/// `ui.waitUntilGone` succeed on the empty first poll.
void main() {
  setUp(() {
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
    UiDriver.loaderTest = (widget) => widget is CircularProgressIndicator;
  });

  tearDown(() {
    UiDriver.loaderTest = null;
  });

  testWidgets(
    'waitUntilGone waits for a late loader before treating it as gone',
    (tester) async {
      final showLoader = ValueNotifier<bool>(false);
      addTearDown(showLoader.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showLoader,
              builder: (context, loading, _) {
                if (!loading) {
                  return const Text('Ready', key: ValueKey('ready'));
                }
                return const CircularProgressIndicator(
                  key: ValueKey('jobLoader'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      var finished = false;
      final pending = UiDriver.waitUntilGone({
        'key': 'jobLoader',
        'timeoutSeconds': 2,
      }).whenComplete(() => finished = true);

      // One poll cycle with the loader still absent.
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        finished,
        isFalse,
        reason:
            'waitUntilGone must not succeed on the first absent poll when '
            'a loader may still be about to appear',
      );

      showLoader.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(finished, isFalse, reason: 'loader is on screen');

      showLoader.value = false;
      await tester.pump();

      final result = await _awaitWhilePumping(tester, pending);
      expect(result['status'], 'ok');
      expect(find.byKey(const ValueKey('jobLoader')), findsNothing);
    },
  );
}
