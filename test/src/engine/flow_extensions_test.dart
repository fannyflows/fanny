@TestOn('vm')
library;

import 'dart:convert';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _flow(String source) =>
    jsonDecode(source) as Map<String, dynamic>;

void main() {
  group('extensions parsing', () {
    test('missing extensions is an empty map', () {
      final flow = FlowDefinitionJson.fromJson(
        _flow('''
{
  "id": "a",
  "name": "A",
  "steps": [
    { "id": "s", "name": "S", "action": "test.ok", "params": {} }
  ]
}
'''),
      );
      expect(flow.extensions, isEmpty);
      expect(flow.steps.single.extensions, isEmpty);
    });

    test('keeps unknown namespaces on flow and step', () {
      final flow = FlowDefinitionJson.fromJson(
        _flow('''
{
  "id": "a",
  "name": "A",
  "extensions": {
    "web": { "route": "/" },
    "flutter": { "binding": "widgets" }
  },
  "steps": [
    {
      "id": "s",
      "name": "S",
      "action": "test.ok",
      "params": {},
      "extensions": {
        "android": { "id": "btn" },
        "web": { "selector": "#s" }
      }
    }
  ]
}
'''),
      );
      expect(flow.extensions.keys, containsAll(['web', 'flutter']));
      expect(flow.extensions['web'], {'route': '/'});
      expect(
        flow.steps.single.extensions.keys,
        containsAll(['android', 'web']),
      );
      expect(flow.steps.single.extensions['android'], {'id': 'btn'});
    });

    test('skips non-object namespaces and empty keys', () {
      final flow = FlowDefinitionJson.fromJson(
        _flow('''
{
  "id": "a",
  "name": "A",
  "extensions": {
    "": { "nope": true },
    "ok": { "kept": true },
    "bad": "string",
    "alsoBad": 3,
    "list": [1]
  },
  "steps": [
    {
      "id": "s",
      "name": "S",
      "action": "test.ok",
      "params": {},
      "extensions": { "web": { "a": 1 }, "x": null }
    }
  ]
}
'''),
      );
      expect(flow.extensions, {
        'ok': {'kept': true},
      });
      expect(flow.steps.single.extensions, {
        'web': {'a': 1},
      });
    });

    test('non-map extensions field is ignored', () {
      final flow = FlowDefinitionJson.fromJson(
        _flow('''
{
  "id": "a",
  "name": "A",
  "extensions": ["flutter"],
  "steps": [
    {
      "id": "s",
      "name": "S",
      "action": "test.ok",
      "params": {},
      "extensions": "flutter"
    }
  ]
}
'''),
      );
      expect(flow.extensions, isEmpty);
      expect(flow.steps.single.extensions, isEmpty);
    });

    test('catalog with unknown extensions still format-checks as 1.0', () {
      final catalog =
          jsonDecode('''
{
  "fannyFlow": "1.0",
  "extensions": { "web": { "viewport": "desktop" } },
  "flows": [
    {
      "id": "a",
      "name": "A",
      "steps": [
        { "id": "s", "name": "S", "action": "test.ok", "params": {} }
      ]
    }
  ]
}
''')
              as Map<String, dynamic>;
      final format = FannyFlowFormat.of(catalog);
      expect(format.isSupported, isTrue);
      expect(format.warning, isNull);
      expect(
        FlowDefinitionJson.fromJson(
          (catalog['flows'] as List).single as Map<String, dynamic>,
        ).id,
        'a',
      );
    });
  });
}
