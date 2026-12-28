import 'compact_outline.dart';

const outlineDiffFormat = 'fanny-outline-diff/1';

/// One outline change against the previous screen.
final class OutlineDiffEntry {
  const OutlineDiffEntry({required this.mark, required this.line});

  /// `+` added, `-` removed, `~` changed.
  final String mark;
  final String line;
}

/// Compact outline diff. Unchanged rows are omitted.
final class OutlineDiff {
  const OutlineDiff({
    required this.entries,
    required this.added,
    required this.removed,
    required this.changed,
    required this.unchanged,
  });

  final List<OutlineDiffEntry> entries;
  final int added;
  final int removed;
  final int changed;
  final int unchanged;

  bool get isEmpty => entries.isEmpty;

  String text({
    required String status,
    required int count,
    required bool truncated,
  }) {
    return [
      '$outlineDiffFormat status=$status count=$count truncated=$truncated '
          'added=$added removed=$removed changed=$changed '
          'unchanged=$unchanged',
      for (final entry in entries) '${entry.mark} ${entry.line}',
    ].join('\n');
  }

  List<Map<String, String>> get structured => [
    for (final entry in entries) {'mark': entry.mark, 'line': entry.line},
  ];
}

/// Diffs [previous] against [current] using compact outline rows.
///
/// Rows that share a `key` or `identifier` are the same element. A shared
/// identity with a different row is `~`. Other rows match by compact text.
OutlineDiff diffOutlines(List<String> previous, List<String> current) {
  final before = [
    for (final line in previous) _Row(compactOutline([line])),
  ];
  final after = [
    for (final line in current) _Row(compactOutline([line])),
  ];
  final usedBefore = <int>{};
  final usedAfter = <int>{};
  final entries = <OutlineDiffEntry>[];
  var unchanged = 0;

  for (var i = 0; i < before.length; i++) {
    final id = before[i].identity;
    if (id == null) continue;
    for (var j = 0; j < after.length; j++) {
      if (usedAfter.contains(j) || after[j].identity != id) continue;
      usedBefore.add(i);
      usedAfter.add(j);
      if (before[i].line == after[j].line) {
        unchanged++;
      } else {
        entries.add(OutlineDiffEntry(mark: '~', line: after[j].line));
      }
      break;
    }
  }

  final leftoverAfter = <_Row>[];
  for (var j = 0; j < after.length; j++) {
    if (!usedAfter.contains(j)) leftoverAfter.add(after[j]);
  }

  for (var i = 0; i < before.length; i++) {
    if (usedBefore.contains(i)) continue;
    final index = leftoverAfter.indexWhere(
      (other) => other.line == before[i].line,
    );
    if (index >= 0) {
      leftoverAfter.removeAt(index);
      unchanged++;
    } else {
      entries.add(OutlineDiffEntry(mark: '-', line: before[i].line));
    }
  }
  for (final row in leftoverAfter) {
    entries.add(OutlineDiffEntry(mark: '+', line: row.line));
  }

  var added = 0;
  var removed = 0;
  var changed = 0;
  for (final entry in entries) {
    switch (entry.mark) {
      case '+':
        added++;
      case '-':
        removed++;
      case '~':
        changed++;
    }
  }
  return OutlineDiff(
    entries: entries,
    added: added,
    removed: removed,
    changed: changed,
    unchanged: unchanged,
  );
}

final class _Row {
  _Row(this.line) : identity = _identityOf(line);

  final String line;
  final String? identity;
}

String? _identityOf(String compactLine) {
  final elements = outlineElements([compactLine]);
  if (elements.isEmpty) return null;
  final fields = elements.single;
  final key = fields['key'];
  if (key != null && key.isNotEmpty) return 'key:$key';
  final identifier = fields['identifier'];
  if (identifier != null && identifier.isNotEmpty) {
    return 'identifier:$identifier';
  }
  return null;
}
