import 'package:fanny/src/engine/fanny_flow_folders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeFlowPrefixes', () {
    test('adds trailing slashes and drops duplicates', () {
      expect(
        normalizeFlowPrefixes(['assets/qa_flows', 'assets/qa_flows/']),
        ['assets/qa_flows/'],
      );
    });

    test('empty input falls back to the default prefix', () {
      expect(normalizeFlowPrefixes(const []), [kDefaultFlowPrefix]);
    });

    test('keeps package asset prefixes', () {
      expect(
        normalizeFlowPrefixes(['packages/oz_checkout/flows']),
        ['packages/oz_checkout/flows/'],
      );
    });
  });

  group('parseFannyFlowsFromPubspec', () {
    test('returns null when the fanny section is absent', () {
      expect(
        parseFannyFlowsFromPubspec('''
name: app
flutter:
  assets:
    - assets/dev_flows/
'''),
        isNull,
      );
    });

    test('reads a flows list under fanny:', () {
      expect(
        parseFannyFlowsFromPubspec('''
name: app
fanny:
  flows:
    - assets/qa_flows/
    - packages/oz_checkout/flows/
flutter:
  assets:
    - assets/qa_flows/
'''),
        ['assets/qa_flows/', 'packages/oz_checkout/flows/'],
      );
    });

    test('ignores comments and quoted entries', () {
      expect(
        parseFannyFlowsFromPubspec('''
fanny:
  flows:
    # primary
    - "assets/qa_flows/"
    - 'packages/oz_checkout/flows'
'''),
        ['assets/qa_flows/', 'packages/oz_checkout/flows'],
      );
    });

    test('returns empty when flows: is present but has no entries', () {
      expect(
        parseFannyFlowsFromPubspec('''
fanny:
  flows:
flutter:
  assets: []
'''),
        isEmpty,
      );
    });

    test('malformed / non-list flows does not throw', () {
      expect(
        parseFannyFlowsFromPubspec('''
fanny:
  flows: not-a-list
'''),
        isEmpty,
      );
    });

    test('stops at the next top-level key', () {
      expect(
        parseFannyFlowsFromPubspec('''
fanny:
  flows:
    - assets/qa_flows/
dependencies:
  flutter:
    sdk: flutter
'''),
        ['assets/qa_flows/'],
      );
    });
  });

  group('resolveFlowFolders', () {
    test('explicit CLI args win over pubspec', () {
      expect(
        resolveFlowFolders(
          explicit: ['assets/from_cli'],
          pubspecYaml: '''
fanny:
  flows:
    - assets/from_pubspec/
''',
        ),
        ['assets/from_cli'],
      );
    });

    test('uses pubspec when no explicit dirs', () {
      expect(
        resolveFlowFolders(
          pubspecYaml: '''
fanny:
  flows:
    - assets/qa_flows/
    - packages/oz_checkout/flows/
''',
        ),
        ['assets/qa_flows', 'packages/oz_checkout/flows'],
      );
    });

    test('falls back to the default folder', () {
      expect(resolveFlowFolders(), [kDefaultFlowFolder]);
      expect(
        resolveFlowFolders(pubspecYaml: 'name: app\n'),
        [kDefaultFlowFolder],
      );
      expect(
        resolveFlowFolders(
          pubspecYaml: '''
fanny:
  flows:
''',
        ),
        [kDefaultFlowFolder],
      );
    });
  });
}
