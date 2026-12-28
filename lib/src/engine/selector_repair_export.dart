import 'dart:convert';

/// One `selectorRepair` suggestion taken from a failed step's JSON report.
final class SelectorRepairRecord {
  const SelectorRepairRecord({
    required this.flowId,
    required this.flowFile,
    required this.stepId,
    required this.stepIndex,
    required this.action,
    required this.finder,
    required this.previousValue,
    required this.replacement,
    this.line,
  });

  final String flowId;
  final String flowFile;
  final String stepId;
  final int stepIndex;
  final String action;
  final String finder;
  final String previousValue;
  final String replacement;
  final int? line;

  Map<String, Object?> toJson() => {
    'flowId': flowId,
    'flowFile': flowFile,
    'stepId': stepId,
    'stepIndex': stepIndex,
    'action': action,
    'finder': finder,
    'previousValue': previousValue,
    'replacement': replacement,
    if (line != null) 'line': line,
  };

  static SelectorRepairRecord? fromJson(Map<Object?, Object?> raw) {
    final finder = '${raw['finder'] ?? ''}';
    final previous = '${raw['previousValue'] ?? ''}';
    final replacement = '${raw['replacement'] ?? ''}';
    if (finder.isEmpty || previous.isEmpty || replacement.isEmpty) {
      return null;
    }
    final flowId = '${raw['flowId'] ?? ''}';
    final flowFile = '${raw['flowFile'] ?? raw['target'] ?? ''}';
    if (flowId.isEmpty || flowFile.isEmpty) return null;
    return SelectorRepairRecord(
      flowId: flowId,
      flowFile: flowFile,
      stepId: '${raw['stepId'] ?? ''}',
      stepIndex: (raw['stepIndex'] as num?)?.toInt() ?? 0,
      action: '${raw['action'] ?? ''}',
      finder: finder,
      previousValue: previous,
      replacement: replacement,
      line: (raw['line'] as num?)?.toInt(),
    );
  }
}

/// Pure export helpers for CI: collect repairs, rewrite flow JSON, emit a
/// unified patch. Callers own all file I/O.
abstract final class SelectorRepairExport {
  /// Collects repairs from decoded per-flow run reports.
  ///
  /// Only failed/blocked steps with a `selectorRepair` object are included.
  /// [flowFileFor] resolves a catalog path when the repair has no `target`.
  static List<SelectorRepairRecord> collectFromReports(
    Iterable<Map<String, dynamic>> reports, {
    String? Function(String flowId)? flowFileFor,
  }) {
    final out = <SelectorRepairRecord>[];
    for (final report in reports) {
      final flowRaw = report['flow'];
      final stepsRaw = report['steps'];
      if (flowRaw is! Map || stepsRaw is! List) continue;
      final flowId = '${flowRaw['id'] ?? ''}';
      if (flowId.isEmpty) continue;

      for (final raw in stepsRaw) {
        if (raw is! Map) continue;
        final step = raw.cast<String, dynamic>();
        final outcome = '${step['outcome'] ?? ''}';
        if (outcome != 'failed' && outcome != 'blocked') continue;
        final repairRaw = step['selectorRepair'];
        if (repairRaw is! Map) continue;
        final repair = repairRaw.cast<String, dynamic>();
        final finder = '${repair['finder'] ?? ''}';
        final previous = '${repair['previousValue'] ?? ''}';
        final replacement = '${repair['replacement'] ?? ''}';
        if (finder.isEmpty || previous.isEmpty || replacement.isEmpty) {
          continue;
        }
        final target = '${repair['target'] ?? ''}';
        final flowFile = target.isNotEmpty
            ? target
            : (flowFileFor?.call(flowId) ?? '');
        if (flowFile.isEmpty) continue;
        out.add(
          SelectorRepairRecord(
            flowId: flowId,
            flowFile: flowFile,
            stepId: '${step['id'] ?? ''}',
            stepIndex: (step['index'] as num?)?.toInt() ?? 0,
            action: '${step['action'] ?? ''}',
            finder: finder,
            previousValue: previous,
            replacement: replacement,
          ),
        );
      }
    }
    out.sort((a, b) {
      final byFile = a.flowFile.compareTo(b.flowFile);
      if (byFile != 0) return byFile;
      final byFlow = a.flowId.compareTo(b.flowId);
      if (byFlow != 0) return byFlow;
      return a.stepIndex.compareTo(b.stepIndex);
    });
    return out;
  }

  /// Applies every repair aimed at [source] and returns the rewritten text.
  ///
  /// Replaces only the quoted finder value for the matching step, so unrelated
  /// lines stay byte-identical. Throws [FormatException] when a repair cannot
  /// be applied cleanly.
  static String applyToFlowSource(
    String source,
    List<SelectorRepairRecord> repairs,
  ) {
    var next = source;
    for (final repair in repairs) {
      next = _applyOne(next, repair);
    }
    return next;
  }

  /// Builds updated file contents keyed by [SelectorRepairRecord.flowFile].
  static Map<String, String> applyAll({
    required List<SelectorRepairRecord> repairs,
    required Map<String, String> sourcesByPath,
  }) {
    final byFile = <String, List<SelectorRepairRecord>>{};
    for (final repair in repairs) {
      byFile.putIfAbsent(repair.flowFile, () => []).add(repair);
    }
    final out = <String, String>{};
    for (final entry in byFile.entries) {
      final source = sourcesByPath[entry.key];
      if (source == null) {
        throw FormatException('Missing flow file for repair: ${entry.key}');
      }
      out[entry.key] = applyToFlowSource(source, entry.value);
    }
    return out;
  }

  /// Fills [SelectorRepairRecord.line] from the rewritten (or original) source.
  static List<SelectorRepairRecord> withLines(
    List<SelectorRepairRecord> repairs,
    Map<String, String> sourcesByPath,
  ) {
    return [
      for (final repair in repairs)
        SelectorRepairRecord(
          flowId: repair.flowId,
          flowFile: repair.flowFile,
          stepId: repair.stepId,
          stepIndex: repair.stepIndex,
          action: repair.action,
          finder: repair.finder,
          previousValue: repair.previousValue,
          replacement: repair.replacement,
          line: _lineOf(
            sourcesByPath[repair.flowFile] ?? '',
            repair.finder,
            repair.replacement.isNotEmpty
                ? repair.replacement
                : repair.previousValue,
            stepId: repair.stepId,
          ),
        ),
    ];
  }

  /// Pretty JSON document for `selector-repairs.json`.
  static String repairsJson(List<SelectorRepairRecord> repairs) {
    return const JsonEncoder.withIndent('  ').convert({
      'repairs': [for (final repair in repairs) repair.toJson()],
    });
  }

  /// Unified diff for every path in [before] → [after], git-apply friendly.
  static String unifiedPatch({
    required Map<String, String> before,
    required Map<String, String> after,
  }) {
    final paths = after.keys.toList()..sort();
    final buf = StringBuffer();
    for (final path in paths) {
      final oldText = before[path];
      final newText = after[path];
      if (oldText == null || newText == null || oldText == newText) continue;
      buf.write(_unifiedDiff(path, oldText, newText));
    }
    return buf.toString();
  }

  static String _applyOne(String source, SelectorRepairRecord repair) {
    final finderKey = jsonEncode(repair.finder);
    final previous = jsonEncode(repair.previousValue);
    final replacement = jsonEncode(repair.replacement);
    final needle = '$finderKey: $previous';
    final swapped = '$finderKey: $replacement';

    if (source.contains(swapped) && !source.contains(needle)) {
      return source;
    }

    final stepId = repair.stepId;
    if (stepId.isNotEmpty) {
      final idNeedle = '"id": ${jsonEncode(stepId)}';
      final idAt = source.indexOf(idNeedle);
      if (idAt >= 0) {
        final window = _stepWindow(source, idAt);
        final local = window.text.indexOf(needle);
        if (local >= 0) {
          final absolute = window.start + local;
          return source.replaceRange(
            absolute,
            absolute + needle.length,
            swapped,
          );
        }
      }
    }

    final at = source.indexOf(needle);
    if (at < 0) {
      throw FormatException(
        'Could not find ${repair.finder} '
        '"${repair.previousValue}" in ${repair.flowFile}'
        '${stepId.isEmpty ? '' : ' (step $stepId)'}',
      );
    }
    final second = source.indexOf(needle, at + needle.length);
    if (second >= 0) {
      throw FormatException(
        'Ambiguous ${repair.finder} "${repair.previousValue}" in '
        '${repair.flowFile}; refuse to rewrite without a unique match',
      );
    }
    return source.replaceRange(at, at + needle.length, swapped);
  }

  static ({int start, String text}) _stepWindow(String source, int idAt) {
    var start = idAt;
    while (start > 0 && source[start] != '{') {
      start--;
    }
    var depth = 0;
    for (var i = start; i < source.length; i++) {
      final ch = source[i];
      if (ch == '{') depth++;
      if (ch == '}') {
        depth--;
        if (depth == 0) {
          return (start: start, text: source.substring(start, i + 1));
        }
      }
    }
    return (start: idAt, text: source.substring(idAt));
  }

  static int? _lineOf(
    String source,
    String finder,
    String value, {
    required String stepId,
  }) {
    if (source.isEmpty) return null;
    final needle = '${jsonEncode(finder)}: ${jsonEncode(value)}';
    var index = -1;
    if (stepId.isNotEmpty) {
      final idAt = source.indexOf('"id": ${jsonEncode(stepId)}');
      if (idAt >= 0) {
        final window = _stepWindow(source, idAt);
        final local = window.text.indexOf(needle);
        if (local >= 0) index = window.start + local;
      }
    }
    if (index < 0) index = source.indexOf(needle);
    if (index < 0) return null;
    var line = 1;
    for (var i = 0; i < index; i++) {
      if (source.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  static String _unifiedDiff(String path, String before, String after) {
    final a = before.split('\n');
    final b = after.split('\n');
    // Keep a trailing empty entry only when the source ended with a newline.
    if (before.endsWith('\n') && a.isNotEmpty && a.last.isEmpty) {
      a.removeLast();
    }
    if (after.endsWith('\n') && b.isNotEmpty && b.last.isEmpty) {
      b.removeLast();
    }

    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var aEnd = a.length;
    var bEnd = b.length;
    while (aEnd > start && bEnd > start && a[aEnd - 1] == b[bEnd - 1]) {
      aEnd--;
      bEnd--;
    }

    const context = 3;
    final hunkStart = start - context < 0 ? 0 : start - context;
    final aHunkEnd = aEnd + context > a.length ? a.length : aEnd + context;

    final body = StringBuffer();
    var oldLines = 0;
    var newLines = 0;
    for (var i = hunkStart; i < start; i++) {
      body.writeln(' ${a[i]}');
      oldLines++;
      newLines++;
    }
    for (var i = start; i < aEnd; i++) {
      body.writeln('-${a[i]}');
      oldLines++;
    }
    for (var i = start; i < bEnd; i++) {
      body.writeln('+${b[i]}');
      newLines++;
    }
    for (var i = aEnd; i < aHunkEnd; i++) {
      body.writeln(' ${a[i]}');
      oldLines++;
      newLines++;
    }

    final oldStart = hunkStart + 1;
    final newStart = hunkStart + 1;
    final buf = StringBuffer()
      ..writeln('--- a/$path')
      ..writeln('+++ b/$path')
      ..writeln('@@ -$oldStart,$oldLines +$newStart,$newLines @@')
      ..write(body);
    return buf.toString();
  }
}
