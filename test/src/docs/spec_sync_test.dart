@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

Set<String> _keys(Object? def) =>
    ((def as Map)['properties'] as Map).keys.cast<String>().toSet();

/// The backticked first cells of the table under `## [heading]`.
Set<String> _rows(String markdown, String heading) {
  final start = markdown.indexOf('## $heading\n');
  expect(start, isNot(-1), reason: 'spec/inventory.md has no "$heading"');
  final end = markdown.indexOf('\n## ', start + 1);
  final section = markdown.substring(start, end == -1 ? null : end);
  return RegExp(
    r'^\| `([^`]+)`.*\| (Portable|Flutter-specific) \|',
    multiLine: true,
  ).allMatches(section).map((m) => m.group(1)!).toSet();
}

void main() {
  final schema = _json('spec/schema/1.0.json');
  final defs = schema[r'$defs'] as Map<String, dynamic>;
  final step = defs['step'] as Map<String, dynamic>;
  final params = (step['properties'] as Map)['params'];
  final sections = {
    'Catalog': _keys(schema),
    'Flow': _keys(defs['flow']),
    'Step': _keys(step),
    'Params and finders': _keys(params),
    'Nested finders': _keys(defs['finder']),
    'Assertions': _keys(defs['assertion']),
    'When': _keys(defs['when']),
    'Repeat': _keys(defs['repeat']),
  };

  test('the schema id is the published URL', () {
    expect(schema[r'$schema'], 'https://json-schema.org/draft/2020-12/schema');
    expect(schema[r'$id'], FannyFlowFormat.schemaUrl);
    expect(FannyFlowFormat.schemaUrl, endsWith('/schema/1.0.json'));
    expect(
      File('website/scripts/sync-docs.mjs').readAsStringSync(),
      contains("const SCHEMA_OUT = path.join(websiteRoot, 'public/schema');"),
    );
    expect(
      File('website/scripts/verify-dist.mjs').readAsStringSync(),
      contains("'schema/1.0.json'"),
    );
    expect(
      File('.github/workflows/deploy-website.yml').readAsStringSync(),
      contains('pages deploy website/dist'),
    );
  });

  test('the inventory lists every schema key and action', () {
    final inventory = File('spec/inventory.md').readAsStringSync();
    sections.forEach((heading, keys) {
      expect(_rows(inventory, heading), keys, reason: heading);
    });
    expect(_rows(inventory, 'Actions'), {
      ...fannyUiActions,
      fannyRunFlowAction,
      'app.*',
    });
  });

  test('the legacy schema describes the same keys', () {
    final legacy = _json('schema/fanny-flow.schema.json');
    expect(_keys(legacy), sections['Catalog']);
    expect(legacy[r'$defs'], defs);
  });

  test('the fixture catalog uses every key and parses', () {
    final fixture = _json('test/fixtures/flows/every_key.json');
    expect(fixture[r'$schema'], FannyFlowFormat.schemaUrl);
    expect(fixture.keys.toSet(), sections['Catalog']);
    final flow = (fixture['flows'] as List).single as Map<String, dynamic>;
    expect(flow.keys.toSet(), sections['Flow']);
    final first = (flow['steps'] as List).single as Map<String, dynamic>;
    expect(first.keys.toSet(), sections['Step']);
    expect(
      (first['params'] as Map).keys.toSet(),
      sections['Params and finders'],
    );
    expect(FlowDefinitionJson.fromJson(flow).steps, hasLength(1));
  });
}
