import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FlowDefinition.tags', () {
    test('defaults to empty and is optional in JSON', () {
      final flow = FlowDefinitionJson.fromJson({
        'id': 'a',
        'name': 'A',
        'steps': [
          {'id': 's', 'name': 'S', 'action': 'ui.tap', 'params': {'key': 'k'}},
        ],
      });
      expect(flow.tags, isEmpty);
      expect(flow.hasAllTags(const []), isTrue);
      expect(flow.hasAllTags(const ['smoke']), isFalse);
    });

    test('parses tags and matches every required label', () {
      final flow = FlowDefinitionJson.fromJson({
        'id': 'a',
        'name': 'A',
        'tags': ['smoke', 'p0'],
        'steps': [
          {'id': 's', 'name': 'S', 'action': 'ui.tap', 'params': {'key': 'k'}},
        ],
      });
      expect(flow.tags, ['smoke', 'p0']);
      expect(flow.hasAllTags(const ['smoke']), isTrue);
      expect(flow.hasAllTags(const ['smoke', 'p0']), isTrue);
      expect(flow.hasAllTags(const ['smoke', 'quarantine']), isFalse);
    });

    test('rejects a non-list tags field', () {
      expect(
        () => FlowDefinitionJson.fromJson({
          'id': 'a',
          'name': 'A',
          'tags': 'smoke',
          'steps': [
            {
              'id': 's',
              'name': 'S',
              'action': 'ui.tap',
              'params': {'key': 'k'},
            },
          ],
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('FlowCatalogLint invalid-tags', () {
    test('reports a bad tags shape', () {
      final issues = FlowCatalogLint.run({
        'bad.json': {
          'flows': [
            {
              'id': 'a',
              'name': 'A',
              'tags': 'smoke',
              'steps': [
                {
                  'id': 's',
                  'name': 'S',
                  'action': 'ui.tap',
                  'params': {'key': 'k'},
                },
              ],
            },
          ],
        },
      });
      expect(issues.any((i) => i.rule == 'invalid-tags'), isTrue);
    });

    test('accepts a well-formed tags list', () {
      final issues = FlowCatalogLint.run({
        'ok.json': {
          'flows': [
            {
              'id': 'a',
              'name': 'A',
              'tags': ['smoke', 'p0'],
              'steps': [
                {
                  'id': 's',
                  'name': 'S',
                  'action': 'ui.tap',
                  'params': {'key': 'k'},
                },
              ],
            },
          ],
        },
      });
      expect(issues.where((i) => i.rule == 'invalid-tags'), isEmpty);
    });
  });
}
