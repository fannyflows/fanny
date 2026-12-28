@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('doc/ci-recipes.md covers GitLab, Azure, Codemagic and Bitrise', () {
    final file = File('doc/ci-recipes.md');
    expect(file.existsSync(), isTrue);
    final body = file.readAsStringSync();

    for (final heading in [
      '## GitLab CI',
      '## Azure DevOps',
      '## Codemagic',
      '## Bitrise',
    ]) {
      expect(body, contains(heading));
    }

    for (final marker in [
      'FANNY_REPORT_DIR',
      'FANNY_GATE_TAGS',
      'FANNY_GATE_SHARD',
      'junit.xml',
      'flutter test test/flow_gate_test.dart',
    ]) {
      expect(body, contains(marker));
    }
  });
}
