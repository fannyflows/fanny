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
    throw TimeoutException('future did not finish in ${budget.inSeconds}s');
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

  testWidgets('leftOf and rightOf follow on-screen geometry', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Text('Alpha', key: ValueKey('alpha')),
              SizedBox(width: 24),
              Text('Beta', key: ValueKey('beta')),
              SizedBox(width: 24),
              Text('Gamma', key: ValueKey('gamma')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      UiDriver.countVisibleMatches({
        'key': 'alpha',
        'leftOf': {'key': 'beta'},
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'gamma',
        'rightOf': {'key': 'beta'},
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'gamma',
        'leftOf': {'key': 'beta'},
      }),
      0,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'alpha',
        'rightOf': {'key': 'beta'},
      }),
      0,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'alpha',
        'leftOf': {'text': 'Beta'},
        'rightOf': {'key': 'missing'},
      }),
      1,
    );
  });

  testWidgets('checked matches checkboxes, switches, and radios', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Checkbox(
                key: const ValueKey('on'),
                value: true,
                onChanged: (_) {},
              ),
              SizedBox(
                key: const ValueKey('agreeRow'),
                child: Checkbox(value: true, onChanged: (_) {}),
              ),
              Checkbox(
                key: const ValueKey('off'),
                value: false,
                onChanged: (_) {},
              ),
              Switch(
                key: const ValueKey('switchOn'),
                value: true,
                onChanged: (_) {},
              ),
              Semantics(
                key: const ValueKey('radioOn'),
                checked: true,
                child: const Text('Plan A'),
              ),
              const Text('Plain', key: ValueKey('plain')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(UiDriver.countVisibleMatches({'key': 'on', 'checked': true}), 1);
    expect(
      UiDriver.countVisibleMatches({'key': 'agreeRow', 'checked': true}),
      1,
    );
    expect(UiDriver.countVisibleMatches({'key': 'off', 'checked': false}), 1);
    expect(UiDriver.countVisibleMatches({'key': 'on', 'checked': false}), 0);
    expect(
      UiDriver.countVisibleMatches({'key': 'switchOn', 'checked': true}),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({'key': 'radioOn', 'checked': true}),
      1,
    );
    expect(UiDriver.countVisibleMatches({'key': 'plain', 'checked': true}), 0);
    expect(UiDriver.countVisibleMatches({'key': 'plain', 'checked': false}), 0);
    expect(UiDriver.countVisibleMatches({'checked': true}), greaterThan(0));
  });

  testWidgets('selected matches chips and list tiles', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FilterChip(
                key: const ValueKey('chipOn'),
                label: const Text('News'),
                selected: true,
                onSelected: (_) {},
              ),
              FilterChip(
                key: const ValueKey('chipOff'),
                label: const Text('Sport'),
                selected: false,
                onSelected: (_) {},
              ),
              const ListTile(
                key: ValueKey('tileOn'),
                title: Text('Inbox'),
                selected: true,
              ),
              Semantics(
                key: const ValueKey('tabOn'),
                selected: true,
                child: const Text('Overview'),
              ),
              const Text('Plain', key: ValueKey('plain')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      UiDriver.countVisibleMatches({'key': 'chipOn', 'selected': true}),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({'key': 'chipOff', 'selected': false}),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({'key': 'chipOn', 'selected': false}),
      0,
    );
    expect(
      UiDriver.countVisibleMatches({'key': 'tileOn', 'selected': true}),
      1,
    );
    expect(UiDriver.countVisibleMatches({'key': 'tabOn', 'selected': true}), 1);
    expect(UiDriver.countVisibleMatches({'key': 'plain', 'selected': true}), 0);
    expect(
      UiDriver.countVisibleMatches({'key': 'plain', 'selected': false}),
      0,
    );
  });

  testWidgets('textRegex matches, misses, and honors ignoreCase', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Text('Order 42', key: ValueKey('order')),
              const Text('Draft', key: ValueKey('draft')),
              Semantics(
                key: const ValueKey('labelled'),
                label: 'Ticket 7',
                child: const SizedBox(width: 20, height: 20),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      UiDriver.countVisibleMatches({
        'key': 'order',
        'textRegex': r'^Order \d+$',
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'draft',
        'textRegex': r'^Order \d+$',
      }),
      0,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'order',
        'textRegex': r'^order \d+$',
      }),
      0,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'order',
        'textRegex': r'^order \d+$',
        'ignoreCase': true,
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({
        'key': 'labelled',
        'textRegex': r'Ticket \d+',
      }),
      1,
    );
    expect(
      UiDriver.countVisibleMatches({'textRegex': r'^Order \d+$'}),
      greaterThan(0),
    );
  });

  testWidgets('an invalid textRegex fails the step with the pattern', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Order 42'))),
    );
    await tester.pump();

    expect(
      () => UiDriver.countVisibleMatches({'textRegex': '['}),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('textRegex'), contains('[')),
        ),
      ),
    );

    await expectLater(
      UiDriver.waitFor({'textRegex': '[', 'timeoutSeconds': 5}),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('not a valid regular expression'),
        ),
      ),
    );
  });

  testWidgets('relative, state, and textRegex constraints combine', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Text('Anchor', key: ValueKey('anchor')),
              const SizedBox(width: 16),
              FilterChip(
                key: const ValueKey('picked'),
                label: const Text('Order 9'),
                selected: true,
                onSelected: (_) => taps++,
              ),
              const SizedBox(width: 16),
              FilterChip(
                key: const ValueKey('other'),
                label: const Text('Order 8'),
                selected: false,
                onSelected: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final finder = {
      'key': 'picked',
      'selected': true,
      'textRegex': r'^Order \d+$',
      'rightOf': {'key': 'anchor'},
    };
    expect(UiDriver.countVisibleMatches(finder), 1);

    await _awaitWhilePumping(tester, UiDriver.tap(finder));
    expect(taps, 1);

    expect(
      UiDriver.countVisibleMatches({
        'key': 'picked',
        'selected': true,
        'textRegex': r'^Missing',
        'rightOf': {'key': 'anchor'},
      }),
      0,
    );
  });
}
