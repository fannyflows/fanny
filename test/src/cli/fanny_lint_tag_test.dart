@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fanny_lint --tag', () {
    test('filters flow-scoped issues to matching tags', () {
      final dir = Directory.systemTemp.createTempSync('fanny_lint_tag_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      File('${dir.path}/flows.json').writeAsStringSync(
        jsonEncode({
          'flows': [
            {
              'id': 'smoke',
              'name': 'Smoke',
              'tags': ['smoke'],
              'steps': [
                {
                  'id': 's',
                  'name': 'S',
                  'action': 'ui.tap',
                  'params': {'key': 'ok'},
                },
              ],
            },
            {
              'id': 'broken',
              'name': 'Broken',
              'tags': ['nightly'],
              'steps': [
                {
                  'id': 's',
                  'name': 'S',
                  'action': 'ui.tap',
                  'params': {},
                },
              ],
            },
          ],
        }),
      );

      final all = Process.runSync('dart', [
        'run',
        'fanny:fanny_lint',
        dir.path,
        '--json',
      ], workingDirectory: Directory.current.path);
      expect(all.exitCode, 1, reason: '${all.stderr}\n${all.stdout}');
      final allBody = jsonDecode(all.stdout as String) as Map<String, Object?>;
      expect(allBody['ok'], isFalse);

      final tagged = Process.runSync('dart', [
        'run',
        'fanny:fanny_lint',
        dir.path,
        '--tag=smoke',
        '--json',
      ], workingDirectory: Directory.current.path);
      expect(tagged.exitCode, 0, reason: '${tagged.stderr}\n${tagged.stdout}');
      final taggedBody =
          jsonDecode(tagged.stdout as String) as Map<String, Object?>;
      expect(taggedBody['ok'], isTrue);
      expect(taggedBody['tag'], ['smoke']);
    });
  });
}
