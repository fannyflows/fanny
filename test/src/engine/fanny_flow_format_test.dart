import 'dart:convert';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _catalog([Object? version]) => {
  if (version != null) 'fannyFlow': version,
  'flows': [
    {
      'id': 'smoke',
      'name': 'Smoke',
      'layer': 'ui',
      'steps': [
        {'id': 'back', 'name': 'Back', 'action': 'ui.back'},
      ],
    },
  ],
};

Future<FlowCatalogLoad> _load(Map<String, Object?> catalog) =>
    FlowCatalogLoader.readCatalogs([
      'a.json',
    ], (_) async => jsonEncode(catalog));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a missing version reads as 1.0', () async {
    final format = FannyFlowFormat.of(_catalog());
    expect('$format', '1.0');
    expect(format.error, isNull);
    expect(format.warning, isNull);

    final load = await _load(_catalog());
    expect(load.flows, hasLength(1));
    expect(load.notice, isNull);
  });

  test('1.0 loads without a notice', () async {
    final load = await _load(_catalog('1.0'));
    expect(load.flows, hasLength(1));
    expect(load.notice, isNull);
    expect(FlowCatalogLint.run({'a.json': _catalog('1.0')}), isEmpty);
  });

  test('an unsupported major version is rejected', () async {
    final catalog = _catalog('2.0');
    final load = await _load(catalog);
    expect(load.flows, isEmpty);
    expect(load.notice, contains('Unsupported flow format 2.0'));

    final pasted = FlowCatalogPaste.parse(jsonEncode(catalog));
    expect(pasted, isA<FlowCatalogPasteError>());

    final issues = FlowCatalogLint.run({'a.json': catalog});
    expect(issues.single.rule, 'unsupported-format');
    expect(issues.single.isError, isTrue);
  });

  test('a malformed version is rejected', () {
    for (final bad in [1.0, '1', 'v1.0', '1.0.0', '']) {
      expect(FannyFlowFormat.of(_catalog(bad)).isSupported, isFalse);
    }
    expect(FannyFlowFormat.of({'fannyFlow': null}).isSupported, isFalse);
  });

  test('a newer minor version loads with a warning', () async {
    final catalog = _catalog('1.3');
    final load = await _load(catalog);
    expect(load.flows, hasLength(1));
    expect(load.notice, contains('1.3 is newer than 1.0'));

    final pasted = FlowCatalogPaste.parse(jsonEncode(catalog));
    expect(pasted, isA<FlowCatalogPasteOk>());
    final issue = (pasted as FlowCatalogPasteOk).issues.single;
    expect(issue.rule, 'newer-format');
    expect(issue.severity, FlowLintSeverity.warning);
  });

  test('a host catalog with a newer minor version warns too', () async {
    FannyAssets.extraCatalog = () async => jsonEncode(_catalog('1.1'));
    addTearDown(() {
      FannyAssets.extraCatalog = null;
      FlowCatalog.replace(const []);
    });
    final load = await FlowCatalogLoader.load();
    expect(load.notice, contains('1.1 is newer than 1.0'));
  });
}
