@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Map<String, Object?>> _step(
  WidgetTester tester,
  String action,
  Map<String, Object?> params, {
  List<Map<String, Object?>>? expect,
}) async {
  Map<String, Object?>? body;
  unawaited(
    FannyService.handle('step', {
      'action': action,
      'params': jsonEncode(params),
      if (expect != null) 'expect': jsonEncode(expect),
    }).then((answer) => body = answer),
  );
  for (var i = 0; i < 200 && body == null; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return body!;
}

Map<String, dynamic> _recorded(Map<String, Object?> body) {
  expect(body['ok'], isTrue, reason: '${body['error']}');
  return body['recorded']! as Map<String, dynamic>;
}

/// Checks the parts of the flow schema an exported catalog uses.
void _expectSchemaValid(Map<String, dynamic> catalog) {
  final schema =
      jsonDecode(File('spec/schema/1.0.json').readAsStringSync())
          as Map<String, dynamic>;
  final defs = schema[r'$defs'] as Map<String, dynamic>;
  void check(Map<String, dynamic> def, Map<String, dynamic> value) {
    final properties = def['properties'] as Map<String, dynamic>;
    for (final name in def['required'] as List<dynamic>? ?? const []) {
      expect(value, contains(name));
    }
    for (final entry in value.entries) {
      final property = properties[entry.key] as Map<String, dynamic>?;
      if (property == null) {
        expect(def['additionalProperties'], isNot(false), reason: entry.key);
        continue;
      }
      final fits = switch (property['type']) {
        'string' => entry.value is String,
        'boolean' => entry.value is bool,
        'integer' => entry.value is int,
        'number' => entry.value is num,
        'array' => entry.value is List,
        'object' => entry.value is Map,
        _ => true,
      };
      expect(fits, isTrue, reason: '${entry.key}=${entry.value}');
      if (property['enum'] case final List<dynamic> allowed) {
        expect(allowed, contains(entry.value));
      }
    }
  }

  check(schema, catalog);
  for (final flow in (catalog['flows'] as List).cast<Map<String, dynamic>>()) {
    check(defs['flow'] as Map<String, dynamic>, flow);
    final stepDef = defs['step'] as Map<String, dynamic>;
    for (final step in (flow['steps'] as List).cast<Map<String, dynamic>>()) {
      check(stepDef, step);
      if (step['params'] case final Map<String, dynamic> params) {
        check(
          (stepDef['properties'] as Map)['params'] as Map<String, dynamic>,
          params,
        );
      }
      for (final rule in step['expect'] as List<dynamic>? ?? const []) {
        check(
          defs['assertion'] as Map<String, dynamic>,
          rule as Map<String, dynamic>,
        );
      }
    }
  }
}

Widget _app(List<Widget> children) => MaterialApp(
  home: Scaffold(
    key: const ValueKey('page'),
    body: Column(children: children),
  ),
);

void main() {
  late FlowRecorder recorder;

  setUp(() {
    FlowHandlerRegistry.instance.clear();
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    FlowCatalog.replace(const []);
    FlowRecordArchive.clear();
    UiDriver.resetRunState();
    recorder = FlowRecorder();
  });

  tearDown(() {
    recorder.dispose();
    FlowRecordArchive.clear();
    UiDriver.widgetTypes.clear();
  });

  testWidgets('a tap by text is recorded once, by its ValueKey', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _app([
        ElevatedButton(
          key: const ValueKey('saveButton'),
          onPressed: () => taps++,
          child: const Text('Save'),
        ),
      ]),
    );
    recorder.start();

    final step = _recorded(await _step(tester, 'ui.tap', {'text': 'Save'}));

    expect(taps, 1);
    expect(recorder.steps, hasLength(1));
    expect(step['id'], 'tap_1');
    expect(step['name'], 'Tap saveButton');
    expect(step['params'], {'key': 'saveButton'});
  });

  testWidgets('identifier beats text when Semantics.identifier is set', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        Semantics(
          identifier: 'refreshList',
          child: TextButton(onPressed: () {}, child: const Text('Again')),
        ),
      ]),
    );
    recorder.start();

    final recorded = _recorded(
      await _step(tester, 'ui.tap', {'text': 'Again'}),
    );

    expect(recorded['params'], {'identifier': 'refreshList'});
  });

  testWidgets('label beats text, and a page key is never used', (tester) async {
    await tester.pumpWidget(
      _app([
        Semantics(
          label: 'Refresh list',
          child: TextButton(onPressed: () {}, child: const Text('Again')),
        ),
        TextButton(onPressed: () {}, child: const Text('Plain')),
      ]),
    );
    recorder.start();

    final labelled = _recorded(
      await _step(tester, 'ui.tap', {'text': 'Again'}),
    );
    final plain = _recorded(
      await _step(tester, 'ui.tap', {'text': 'Plain', 'index': 0}),
    );

    expect(labelled['params'], {'label': 'Refresh list'});
    expect(plain['params'], {'text': 'Plain'});
  });

  testWidgets('an index is replaced by the key of the chosen control', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        TextButton(
          key: const ValueKey('first'),
          onPressed: () {},
          child: const Text('Open'),
        ),
        TextButton(
          key: const ValueKey('second'),
          onPressed: () {},
          child: const Text('Open'),
        ),
      ]),
    );
    recorder.start();

    final step = _recorded(
      await _step(tester, 'ui.tap', {'text': 'Open', 'index': '2'}),
    );

    expect(step['params'], {'key': 'second'});
  });

  testWidgets('a repeated name is scoped by an ancestor key', (tester) async {
    await tester.pumpWidget(
      _app([
        for (final row in ['rowA', 'rowB'])
          Padding(
            key: ValueKey(row),
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Text(row),
                TextButton(onPressed: () {}, child: const Text('Delete')),
              ],
            ),
          ),
      ]),
    );
    recorder.start();

    final step = _recorded(
      await _step(tester, 'ui.tap', {'text': 'Delete', 'index': 2}),
    );

    expect(step['params'], {'text': 'Delete', 'withinKey': 'rowB'});
  });

  testWidgets('a registered type on the keyed widget is kept for repair', (
    tester,
  ) async {
    UiDriver.registerWidgetType('Primary', (w) => w is ElevatedButton);
    await tester.pumpWidget(
      _app([
        ElevatedButton(
          key: const ValueKey('go'),
          onPressed: () {},
          child: const Text('Go'),
        ),
      ]),
    );
    recorder.start();

    final step = _recorded(await _step(tester, 'ui.tap', {'text': 'Go'}));

    expect(step['params'], {'key': 'go', 'type': 'Primary'});
  });

  testWidgets('obscureText entry records \$vars.password, not the typed text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        const TextField(
          key: ValueKey('passwordField'),
          obscureText: true,
        ),
      ]),
    );
    recorder.start();

    final typed = _recorded(
      await _step(tester, 'ui.enterText', {
        'key': 'passwordField',
        'text': 'super-secret',
      }),
    );

    expect(typed['params'], {
      'key': 'passwordField',
      'text': r'$vars.password',
    });
    expect(jsonEncode(recorder.steps), isNot(contains('super-secret')));
    expect(
      FlowCatalogLint.run({
        'recorded.json': {
          'flows': [
            {
              'id': 'recorded',
              'name': 'Recorded',
              'steps': recorder.steps,
            },
          ],
        },
      }),
      isEmpty,
    );
  });

  testWidgets('live typing into obscureText also records \$vars.password', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app([
        TextField(
          key: const ValueKey('passwordField'),
          obscureText: true,
          controller: controller,
        ),
        ElevatedButton(
          key: const ValueKey('next'),
          onPressed: () {},
          child: const Text('Next'),
        ),
      ]),
    );
    recorder.start();

    await tester.tap(find.byKey(const ValueKey('passwordField')));
    await tester.pump();
    controller.text = 'typed-secret';
    controller.notifyListeners();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('next')));
    await tester.pump();

    final enter = recorder.steps.where((s) => s['action'] == 'ui.enterText');
    expect(enter, hasLength(1));
    expect(enter.single['params'], {
      'key': 'passwordField',
      'text': r'$vars.password',
    });
    expect(jsonEncode(recorder.steps), isNot(contains('typed-secret')));
  });

  testWidgets('text entry, waits, scrolls and expects are recorded', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app([
        const TextField(key: ValueKey('emailField')),
        const Text('Welcome', key: ValueKey('greeting')),
      ]),
    );
    recorder.start();

    final typed = _recorded(
      await _step(tester, 'ui.enterText', {
        'type': 'TextField',
        'text': 'ada@field.test',
      }),
    );
    final waited = _recorded(
      await _step(tester, 'ui.waitFor', {'text': 'Welcome'}),
    );
    final scrolled = _recorded(
      await _step(tester, 'ui.scrollUntilVisible', {
        'text': 'Welcome',
        'direction': 'DOWN',
      }),
    );
    final read = _recorded(
      await _step(
        tester,
        'ui.readText',
        {'text': 'Welcome'},
        expect: [
          {'path': 'text', 'equals': 'Welcome'},
        ],
      ),
    );
    final swiped = _recorded(await _step(tester, 'ui.swipe', {}));

    expect(typed['params'], {'key': 'emailField', 'text': 'ada@field.test'});
    expect(waited['params'], {'text': 'Welcome'});
    expect(scrolled['params'], {'key': 'greeting', 'direction': 'down'});
    expect(read['params'], {'key': 'greeting'});
    expect(read['expect'], [
      {'path': 'text', 'equals': 'Welcome'},
    ]);
    expect(swiped['params'], {'direction': 'down'});
    expect(recorder.steps, hasLength(5));
  });

  testWidgets('failed steps and failed expects are left out', (tester) async {
    await tester.pumpWidget(
      _app([const Text('Welcome', key: ValueKey('greeting'))]),
    );
    recorder.start();

    final failed = await _step(
      tester,
      'ui.readText',
      {'key': 'greeting'},
      expect: [
        {'path': 'text', 'equals': 'Bye'},
      ],
    );
    final invalid = await _step(
      tester,
      'ui.readText',
      {'key': 'greeting'},
      expect: [
        {'path': 'text', 'equal': 'Welcome'},
      ],
    );

    expect(failed['ok'], isFalse);
    expect(failed['error'], contains('Bye'));
    expect(invalid['ok'], isFalse);
    expect(invalid['error'], contains('equal'));
    expect(recorder.steps, isEmpty);
  });

  testWidgets('steps outside a recording are not recorded', (tester) async {
    await tester.pumpWidget(
      _app([const Text('Welcome', key: ValueKey('greeting'))]),
    );

    final body = await _step(tester, 'ui.readText', {'key': 'greeting'});

    expect(body['ok'], isTrue);
    expect(body.containsKey('recorded'), isFalse);
  });

  testWidgets('export returns a valid, lint-clean flow that replays', (
    tester,
  ) async {
    var taps = 0;
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    FlowHandlerRegistry.instance.register(
      'app.reset',
      (_) async => {'status': 'ok'},
    );
    await tester.pumpWidget(
      _app([
        TextField(key: const ValueKey('nameField'), controller: controller),
        ElevatedButton(
          key: const ValueKey('saveButton'),
          onPressed: () => taps++,
          child: const Text('Save'),
        ),
      ]),
    );
    recorder.start();

    _recorded(await _step(tester, 'app.reset', {}));
    _recorded(
      await _step(tester, 'ui.enterText', {'key': 'nameField', 'text': 'Ada'}),
    );
    _recorded(await _step(tester, 'ui.tap', {'text': 'Save'}));
    _recorded(
      await _step(
        tester,
        'ui.readText',
        {'key': 'saveButton'},
        expect: [
          {'path': 'text', 'contains': 'Save'},
        ],
      ),
    );

    final body = await FannyService.handle('recording', const {
      'action': 'export',
      'id': 'save_name',
      'name': 'Save name',
      'tags': '["smoke","p0"]',
    });
    expect(body['ok'], isTrue, reason: '${body['error']} ${body['lint']}');
    expect(body['lint'], isNull);
    expect(body['isRecording'], isTrue);

    final catalog =
        jsonDecode(body['catalog']! as String) as Map<String, dynamic>;
    _expectSchemaValid(catalog);
    expect(FlowCatalogLint.run({'save_name.json': catalog}), isEmpty);
    final flowJson = (catalog['flows'] as List).single as Map<String, dynamic>;
    expect(flowJson['id'], 'save_name');
    expect(flowJson['tags'], ['smoke', 'p0']);

    final again = await FannyService.handle('recording', const {
      'action': 'export',
      'id': 'save_name',
      'name': 'Save name',
      'tags': 'smoke,p0',
    });
    expect(again['catalog'], body['catalog']);

    recorder.end();
    controller.clear();
    final cubit = FlowRunnerCubit();
    var done = false;
    unawaited(
      cubit
          .runFlow(FlowDefinitionJson.fromJson(flowJson))
          .then((_) => done = true),
    );
    for (var i = 0; i < 400 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done, isTrue);
    expect(cubit.state, isA<FlowRunnerStateFlowCompleted>());
    expect(taps, 2);
    expect(controller.text, 'Ada');
    await cubit.close();
  });

  test('export needs a recording with steps', () async {
    final none = await FannyService.handle('recording', const {
      'action': 'export',
    });
    FlowRecordArchive.record(
      '{"flows":[{"id":"recorded","name":"Recorded","steps":[]}]}',
      steps: 0,
    );
    final empty = await FannyService.handle('recording', const {
      'action': 'export',
    });

    expect(none['ok'], isFalse);
    expect(empty['error'], contains('no steps'));
  });
}
