import 'dart:async';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    UiFlowConfig.configure(pace: UiFlowPace.fast);
    UiDriver.registerWidgetType(
      'ElevatedButton',
      (widget) => widget is ElevatedButton,
    );
  });

  tearDown(() {
    UiFlowConfig.resetPace();
    UiDriver.widgetTypes.clear();
  });

  testWidgets('identifier matches Semantics.identifier exactly', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Semantics(
              identifier: 'saveButton',
              button: true,
              child: ElevatedButton(
                onPressed: () => taps++,
                child: const Text('Save'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await _awaitWhilePumping(
      tester,
      UiDriver.tap({'identifier': 'saveButton'}),
    );
    expect(taps, 1);
    expect(UiDriver.countVisibleMatches({'identifier': 'saveButton'}), 1);
    expect(UiDriver.countVisibleMatches({'identifier': 'save'}), 0);
  });

  testWidgets('missing identifier fails the wait', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Semantics(
            identifier: 'present',
            child: const Text('Here'),
          ),
        ),
      ),
    );
    await tester.pump();

    await expectLater(
      UiDriver.waitFor({
        'identifier': 'absent',
        'timeoutSeconds': 0,
      }),
      throwsA(
        isA<TimeoutException>().having(
          (e) => e.message,
          'message',
          contains('identifier=absent'),
        ),
      ),
    );
  });

  testWidgets('nested Semantics identifiers match the named node', (
    tester,
  ) async {
    var outer = 0;
    var inner = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Semantics(
            identifier: 'form',
            child: Column(
              children: [
                Semantics(
                  identifier: 'emailField',
                  child: const TextField(),
                ),
                Semantics(
                  identifier: 'submit',
                  button: true,
                  child: ElevatedButton(
                    onPressed: () => inner++,
                    child: const Text('Submit'),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => outer++,
                  child: const Text('Other'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(UiDriver.countVisibleMatches({'identifier': 'form'}), 1);
    expect(UiDriver.countVisibleMatches({'identifier': 'emailField'}), 1);
    expect(UiDriver.countVisibleMatches({'identifier': 'submit'}), 1);

    await _awaitWhilePumping(
      tester,
      UiDriver.tap({'identifier': 'submit'}),
    );
    expect(inner, 1);
    expect(outer, 0);
  });

  testWidgets('duplicate identifiers need index or unique fails', (
    tester,
  ) async {
    final taps = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Semantics(
                identifier: 'row',
                button: true,
                child: ElevatedButton(
                  onPressed: () => taps.add(0),
                  child: const Text('A'),
                ),
              ),
              Semantics(
                identifier: 'row',
                button: true,
                child: ElevatedButton(
                  onPressed: () => taps.add(1),
                  child: const Text('B'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(UiDriver.countVisibleMatches({'identifier': 'row'}), 2);
    Object? uniqueError;
    try {
      await _awaitWhilePumping(
        tester,
        UiDriver.tap({'identifier': 'row', 'unique': true}),
      );
    } catch (e) {
      uniqueError = e;
    }
    expect(uniqueError, isA<StateError>());
    await _awaitWhilePumping(
      tester,
      UiDriver.tap({'identifier': 'row', 'index': 1}),
    );
    expect(taps, [1]);
  });

  testWidgets('type and identifier match a wrapped control', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Semantics(
            identifier: 'saveButton',
            button: true,
            child: ElevatedButton(
              onPressed: () {},
              child: const Text('Save'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      UiDriver.countVisibleMatches({
        'type': 'ElevatedButton',
        'identifier': 'saveButton',
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({
        'type': 'ElevatedButton',
        'identifier': 'missing',
      }),
      0,
    );
  });

  testWidgets('identifier is visible on the semantics tree when enabled', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Semantics(
              identifier: 'liveId',
              child: const Text('Live'),
            ),
          ),
        ),
      );
      await tester.pump();

      final data = tester
          .getSemantics(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.identifier == 'liveId',
            ),
          )
          .getSemanticsData();
      expect(data.identifier, 'liveId');
      expect(UiDriver.countVisibleMatches({'identifier': 'liveId'}), 1);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('screen outline includes identifier', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Semantics(
            identifier: 'outlined',
            child: const Text('Outlined'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(UiDriver.screenOutline(), contains('identifier="outlined"'));
  });
}
