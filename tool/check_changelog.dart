// Checks package CHANGELOG files for Unreleased headings.
//
//   dart tool/check_changelog.dart [path ...]
//     Fail if any named file (default: root + fanny_mcp) has an empty
//     `## Unreleased` section. A heading with no bullet before the next
//     `## ` heading is empty.
//
//   dart tool/check_changelog.dart --for-publish <path>
//     Fail if the file still has an `## Unreleased` heading at all.
//     Released packages must not ship that section.
import 'dart:io';

final _unreleasedHeading = RegExp(
  r'^##\s+Unreleased\s*$',
  multiLine: true,
  caseSensitive: false,
);

final _nextH2 = RegExp(r'^##\s+', multiLine: true);

final _bullet = RegExp(r'^\s*-\s+\S', multiLine: true);

/// Whether [body] contains an `## Unreleased` heading.
bool hasUnreleasedHeading(String body) => _unreleasedHeading.hasMatch(body);

/// Body of the Unreleased section, or null when the heading is absent.
String? unreleasedSection(String body) {
  final match = _unreleasedHeading.firstMatch(body);
  if (match == null) return null;
  final start = match.end;
  final next = _nextH2.firstMatch(body.substring(start));
  final end = next == null ? body.length : start + next.start;
  return body.substring(start, end);
}

/// Null when [body] is fine for the working tree; otherwise a short reason.
///
/// An Unreleased heading is allowed only when it has at least one bullet.
String? emptyUnreleasedProblem(String body) {
  final section = unreleasedSection(body);
  if (section == null) return null;
  if (_bullet.hasMatch(section)) return null;
  return '## Unreleased has no bullets — remove the heading or add entries';
}

/// Null when [body] is fine to publish; otherwise a short reason.
String? publishUnreleasedProblem(String body) {
  if (!hasUnreleasedHeading(body)) return null;
  return '## Unreleased must not ship — rename it to the release version '
      'before tagging';
}

Never _bail(String message) {
  stderr.writeln('check_changelog: $message');
  exit(1);
}

void _checkPaths(List<String> paths, {required bool forPublish}) {
  var failed = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('check_changelog: $path is missing');
      failed = true;
      continue;
    }
    final body = file.readAsStringSync();
    final problem = forPublish
        ? publishUnreleasedProblem(body)
        : emptyUnreleasedProblem(body);
    if (problem == null) {
      stdout.writeln('check_changelog: $path ok');
      continue;
    }
    stderr.writeln('check_changelog: $path: $problem');
    failed = true;
  }
  if (failed) exit(1);
}

void main(List<String> args) {
  final forPublish = args.contains('--for-publish');
  final paths = args.where((a) => !a.startsWith('--')).toList();
  final unknown = args
      .where((a) => a.startsWith('--') && a != '--for-publish')
      .toList();
  if (unknown.isNotEmpty) {
    _bail('unknown flag(s): ${unknown.join(', ')}');
  }
  if (forPublish) {
    if (paths.length != 1) {
      _bail('usage: dart run tool/check_changelog.dart --for-publish <path>');
    }
    _checkPaths(paths, forPublish: true);
    return;
  }
  _checkPaths(
    paths.isEmpty
        ? const ['CHANGELOG.md', 'packages/fanny_mcp/CHANGELOG.md']
        : paths,
    forPublish: false,
  );
}
