@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/check_changelog.dart' as changelog;

void main() {
  group('empty Unreleased detection', () {
    test('allows a missing Unreleased heading', () {
      expect(
        changelog.emptyUnreleasedProblem('## 1.0.0\n\n- shipped\n'),
        isNull,
      );
    });

    test('allows Unreleased when it has a bullet', () {
      expect(
        changelog.emptyUnreleasedProblem(
          '## Unreleased\n\n### Fixed\n\n- a fix\n\n## 1.0.0\n',
        ),
        isNull,
      );
    });

    test('rejects an empty Unreleased section', () {
      expect(
        changelog.emptyUnreleasedProblem(
          '## Unreleased\n\n## 1.0.0\n\n- shipped\n',
        ),
        contains('no bullets'),
      );
    });

    test('rejects Unreleased with only a subsection heading', () {
      expect(
        changelog.emptyUnreleasedProblem(
          '## Unreleased\n\n### Fixed\n\n## 1.0.0\n',
        ),
        contains('no bullets'),
      );
    });
  });

  group('publish Unreleased detection', () {
    test('allows a changelog with no Unreleased heading', () {
      expect(
        changelog.publishUnreleasedProblem('## 1.0.0\n\n- shipped\n'),
        isNull,
      );
    });

    test('rejects any Unreleased heading, even with bullets', () {
      expect(
        changelog.publishUnreleasedProblem(
          '## Unreleased\n\n- not yet cut\n\n## 1.0.0\n',
        ),
        contains('must not ship'),
      );
    });
  });

  group('repo changelogs', () {
    for (final path in ['CHANGELOG.md', 'packages/fanny_mcp/CHANGELOG.md']) {
      test('$path has no empty Unreleased section', () {
        expect(File(path).existsSync(), isTrue, reason: 'missing $path');
        expect(
          changelog.emptyUnreleasedProblem(File(path).readAsStringSync()),
          isNull,
          reason: '$path has an empty ## Unreleased heading',
        );
      });
    }
  });
}
