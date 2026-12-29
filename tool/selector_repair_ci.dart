// Writes selector-repairs.json / .patch from Fanny CI / gate report files.
//
// Shared by `bin/fanny_ci.dart`. The widget-test gate inlines the same logic
// against in-memory reports so hosts need no extra import from tool/.
import 'dart:convert';
import 'dart:io';

// Import the pure-Dart export helpers only. `package:fanny/fanny.dart` pulls
// the whole Flutter UI barrel and breaks `dart run fanny:fanny_ci`.
import 'package:fanny/src/engine/selector_repair_export.dart';

/// Result of exporting selector repairs from a report directory.
class SelectorRepairCiResult {
  const SelectorRepairCiResult({
    required this.repairs,
    required this.jsonPath,
    required this.patchPath,
    required this.applied,
  });

  final List<SelectorRepairRecord> repairs;
  final String? jsonPath;
  final String? patchPath;
  final bool applied;

  int get count => repairs.length;
}

/// Reads per-flow JSON reports under [reportDir], writes
/// `selector-repairs.json` and a unified `selector-repairs.patch` (or
/// [patchPath]), and optionally applies the rewrites to the flow files.
SelectorRepairCiResult exportSelectorRepairs({
  required String reportDir,
  String? patchPath,
  String? flowsDir,
  bool apply = false,
}) {
  final dir = Directory(reportDir);
  if (!dir.existsSync()) {
    return const SelectorRepairCiResult(
      repairs: [],
      jsonPath: null,
      patchPath: null,
      applied: false,
    );
  }

  final reports = <Map<String, dynamic>>[];
  for (final entity in dir.listSync()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    if (!name.endsWith('.json')) continue;
    if (name == 'batch.json' ||
        name == 'junit.xml' ||
        name == 'selector-repairs.json' ||
        name == 'fanny-screenshots.json') {
      continue;
    }
    try {
      final decoded = jsonDecode(entity.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        reports.add(decoded);
      } else if (decoded is Map) {
        reports.add(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      continue;
    }
  }

  final index = flowsDir == null || flowsDir.trim().isEmpty
      ? const <String, String>{}
      : _indexFlowsById(Directory(flowsDir));

  final collected = SelectorRepairExport.collectFromReports(
    reports,
    flowFileFor: (id) => index[id],
  );
  if (collected.isEmpty) {
    return const SelectorRepairCiResult(
      repairs: [],
      jsonPath: null,
      patchPath: null,
      applied: false,
    );
  }

  final sources = <String, String>{};
  final usable = <SelectorRepairRecord>[];
  for (final repair in collected) {
    if (!sources.containsKey(repair.flowFile)) {
      final file = File(repair.flowFile);
      if (!file.existsSync()) {
        stderr.writeln('selector repair skipped: missing ${repair.flowFile}');
        continue;
      }
      sources[repair.flowFile] = file.readAsStringSync();
    }
    usable.add(repair);
  }
  if (usable.isEmpty) {
    return const SelectorRepairCiResult(
      repairs: [],
      jsonPath: null,
      patchPath: null,
      applied: false,
    );
  }

  final updated = SelectorRepairExport.applyAll(
    repairs: usable,
    sourcesByPath: sources,
  );
  final withLines = SelectorRepairExport.withLines(usable, updated);
  final jsonPath = '$reportDir/selector-repairs.json';
  final resolvedPatch = patchPath?.trim().isNotEmpty == true
      ? patchPath!.trim()
      : '$reportDir/selector-repairs.patch';
  File(jsonPath).writeAsStringSync(SelectorRepairExport.repairsJson(withLines));
  File(resolvedPatch).writeAsStringSync(
    SelectorRepairExport.unifiedPatch(before: sources, after: updated),
  );

  if (apply) {
    for (final entry in updated.entries) {
      File(entry.key).writeAsStringSync(entry.value);
    }
  }

  return SelectorRepairCiResult(
    repairs: withLines,
    jsonPath: jsonPath,
    patchPath: resolvedPatch,
    applied: apply,
  );
}

Map<String, String> _indexFlowsById(Directory flowsDir) {
  if (!flowsDir.existsSync()) return const {};
  final out = <String, String>{};
  for (final entity in flowsDir.listSync(recursive: true)) {
    if (entity is! File) continue;
    final path = entity.path.replaceAll(r'\', '/');
    if (!path.endsWith('.json')) continue;
    try {
      final decoded = jsonDecode(entity.readAsStringSync());
      if (decoded is! Map) continue;
      final flows = decoded['flows'];
      if (flows is! List) continue;
      for (final raw in flows) {
        if (raw is! Map) continue;
        final id = '${raw['id'] ?? ''}';
        if (id.isEmpty) continue;
        out.putIfAbsent(id, () => path);
      }
    } on FormatException {
      continue;
    }
  }
  return out;
}
