@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fanny_lint folder resolution', () {
    late Directory root;
    late String packageRoot;

    setUp(() {
      packageRoot = Directory.current.path;
      root = Directory.systemTemp.createTempSync('fanny_lint_folders_');
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    void writeCatalog(String relativeDir) {
      final dir = Directory('${root.path}/$relativeDir')
        ..createSync(recursive: true);
      File('${dir.path}/smoke.json').writeAsStringSync(
        jsonEncode({
          'flows': [
            {
              'id': 'smoke',
              'name': 'Smoke',
              'steps': [
                {
                  'id': 's',
                  'name': 'S',
                  'action': 'ui.tap',
                  'params': {'key': 'ok'},
                },
              ],
            },
          ],
        }),
      );
    }

    ProcessResult runLint(List<String> args) {
      return Process.runSync(
        'dart',
        [
          'run',
          '--packages=$packageRoot/.dart_tool/package_config.json',
          '$packageRoot/bin/fanny_lint.dart',
          ...args,
        ],
        workingDirectory: root.path,
      );
    }

    test('defaults to assets/dev_flows when pubspec has no fanny section', () {
      File('${root.path}/pubspec.yaml').writeAsStringSync('''
name: app
flutter:
  assets:
    - assets/dev_flows/
''');
      writeCatalog('assets/dev_flows');

      final result = runLint(['--print-dirs']);
      expect(result.exitCode, 0, reason: '${result.stderr}\n${result.stdout}');
      expect((result.stdout as String).trim(), 'assets/dev_flows');
    });

    test('resolves pubspec fanny.flows when no dir is passed', () {
      File('${root.path}/pubspec.yaml').writeAsStringSync('''
name: app
fanny:
  flows:
    - assets/qa_flows/
flutter:
  assets:
    - assets/qa_flows/
''');
      writeCatalog('assets/qa_flows');

      final result = runLint(['--print-dirs']);
      expect(result.exitCode, 0, reason: '${result.stderr}\n${result.stdout}');
      expect((result.stdout as String).trim(), 'assets/qa_flows');
    });

    test('explicit dir overrides pubspec', () {
      File('${root.path}/pubspec.yaml').writeAsStringSync('''
name: app
fanny:
  flows:
    - assets/qa_flows/
''');
      writeCatalog('assets/qa_flows');
      writeCatalog('assets/dev_flows');

      final result = runLint(['assets/dev_flows', '--print-dirs']);
      expect(result.exitCode, 0, reason: '${result.stderr}\n${result.stdout}');
      expect((result.stdout as String).trim(), 'assets/dev_flows');
    });

    test('lints every folder from pubspec when no dir is passed', () {
      File('${root.path}/pubspec.yaml').writeAsStringSync('''
name: app
fanny:
  flows:
    - assets/qa_flows/
flutter:
  assets:
    - assets/qa_flows/
''');
      writeCatalog('assets/qa_flows');

      final result = runLint(['--json']);
      expect(result.exitCode, 0, reason: '${result.stderr}\n${result.stdout}');
      final body = jsonDecode(result.stdout as String) as Map<String, Object?>;
      expect(body['ok'], isTrue);
      expect(body['dirs'], ['assets/qa_flows']);
      expect(body['checked'], 1);
    });
  });
}
