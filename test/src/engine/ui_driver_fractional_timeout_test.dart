import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Advance the test clock while [pending] runs. Widget tests use a fake
/// async zone, so `Future.delayed` inside [UiDriver.waitFor] only moves when
/// we [WidgetTester.pump] a duration — never nest another `Future.delayed`
/// here or both sides stall.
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
    throw TimeoutException(
      'future did not finish in ${budget.inSeconds}s',
    );
  }
  if (error != null) throw error!;
  return result;
}

void main() {
  setUp(() {
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    UiFlowConfig.configure(pace: UiFlowPace.fast);
  });

  tearDown(() {
    UiFlowConfig.resetPace();
  });

  test('when.timeoutSeconds keeps fractional values from JSON', () {
    final when = FlowStepWhenJson.fromJson({
      'visible': {'text': 'Ready'},
      'timeoutSeconds': 0.2,
    });
    expect(when, isNotNull);
    expect(when!.timeoutSeconds, 0.2);
  });

  testWidgets(
    'finder timeoutSeconds 0.2 waits and is not treated as 0',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('other'))),
        ),
      );
      await tester.pump();

      final watch = Stopwatch()..start();
      Object? error;
      try {
        await _awaitWhilePumping(
          tester,
          UiDriver.waitFor({
            'text': 'never-shown-label',
            'timeoutSeconds': 0.2,
          }),
        );
      } catch (e) {
        error = e;
      }
      final elapsed = watch.elapsed;

      expect(error, isA<UiFinderNotFound>());
      final message = (error! as UiFinderNotFound).message;
      expect(
        message,
        contains('0.2s'),
        reason: 'timeout message must name the fractional budget',
      );
      expect(
        elapsed.inMilliseconds,
        greaterThanOrEqualTo(150),
        reason: '0.2s must not truncate to Duration.zero',
      );
    },
  );

  testWidgets(
    'finder timeoutSeconds 0 fails without a fractional budget',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: Text('other'))),
        ),
      );
      await tester.pump();

      Object? error;
      try {
        await _awaitWhilePumping(
          tester,
          UiDriver.waitFor({
            'text': 'never-shown-label',
            'timeoutSeconds': 0,
          }),
        );
      } catch (e) {
        error = e;
      }

      expect(error, anyOf(isA<UiFinderNotFound>(), isA<TimeoutException>()));
      final message = error is UiFinderNotFound
          ? error.message
          : (error! as TimeoutException).message!;
      expect(
        message,
        contains('0s'),
        reason: 'control case for the 0.2 message assertion',
      );
      expect(message, isNot(contains('0.2s')));
    },
  );
}
