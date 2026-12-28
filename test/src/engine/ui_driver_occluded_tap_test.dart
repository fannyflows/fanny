import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

Future<T> _awaitWhilePumping<T>(
  WidgetTester tester,
  Future<T> pending, {
  Duration budget = const Duration(seconds: 8),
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
    await tester.pump(const Duration(milliseconds: 50));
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
    UiFlowConfig.forcePointer = false;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
    UiFlowConfig.stepTimeout = const Duration(seconds: 2);
  });

  tearDown(() {
    UiFlowConfig.forcePointer = false;
    UiFlowConfig.stepTimeout = null;
  });

  testWidgets('taps a button at the end of a long scroll after scrolling', (
    tester,
  ) async {
    var tapped = false;
    // Column (not lazy ListView) so the offscreen button exists in the tree.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 80, child: Text('row $i')),
                SizedBox(
                  height: 80,
                  child: ElevatedButton(
                    key: const Key('endButton'),
                    onPressed: () => tapped = true,
                    child: const Text('End'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('endButton')), findsOneWidget);
    expect(find.text('End').hitTestable(), findsNothing);

    final result = await _awaitWhilePumping(
      tester,
      UiDriver.tap({'key': 'endButton'}),
    );

    expect(result['status'], 'ok');
    expect(tapped, isTrue);
  });

  testWidgets(
    'centres a button under a pinned bottom bar so the tap lands',
    (tester) async {
      var tapped = false;
      await tester.binding.setSurfaceSize(const Size(400, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < 12; i++)
                        SizedBox(height: 80, child: Text('row $i')),
                      SizedBox(
                        height: 80,
                        child: ElevatedButton(
                          key: const Key('nearEndButton'),
                          onPressed: () => tapped = true,
                          child: const Text('Near end'),
                        ),
                      ),
                      for (var i = 0; i < 12; i++)
                        SizedBox(height: 80, child: Text('after $i')),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 140,
                  child: Material(
                    elevation: 8,
                    color: Color(0xCC000000),
                    child: Center(child: Text('Pinned bar')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      // Place the button in the bottom band covered by the pinned bar.
      final list = tester.state<ScrollableState>(find.byType(Scrollable));
      const buttonTop = 12 * 80.0;
      const viewHeight = 600.0;
      const barHeight = 140.0;
      list.position.jumpTo(
        buttonTop - (viewHeight - barHeight) + 20,
      );
      await tester.pumpAndSettle();

      expect(
        UiDriver.debugIsHitVisible({'key': 'nearEndButton'}),
        isFalse,
        reason: 'button should sit under the pinned bar before the tap',
      );

      final result = await _awaitWhilePumping(
        tester,
        UiDriver.tap({'key': 'nearEndButton'}),
      );

      expect(result['status'], 'ok');
      expect(tapped, isTrue);
    },
  );

  testWidgets('fails when a modal cover stays over the target', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Center(
                child: ElevatedButton(
                  key: const Key('buried'),
                  onPressed: () {},
                  child: const Text('Buried'),
                ),
              ),
              const Positioned.fill(
                child: ModalBarrier(dismissible: false, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    Object? error;
    try {
      await _awaitWhilePumping(
        tester,
        UiDriver.tap({
          'key': 'buried',
          'timeoutSeconds': 1,
        }),
      );
    } catch (e) {
      error = e;
    }

    expect(error, isA<StateError>());
    expect(
      (error! as StateError).message,
      allOf(contains('covered by'), contains('force')),
    );
  });

  testWidgets('force: true taps through a covering barrier', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Center(
                child: ElevatedButton(
                  key: const Key('underBarrier'),
                  onPressed: () => tapped = true,
                  child: const Text('Under'),
                ),
              ),
              const Positioned.fill(
                child: ModalBarrier(dismissible: false, color: Colors.black26),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final result = await _awaitWhilePumping(
      tester,
      UiDriver.tap({
        'key': 'underBarrier',
        'force': true,
      }),
    );

    expect(result['status'], 'ok');
    expect(tapped, isTrue);
  });
}
