// Standalone report processor for `ci-action/action.yml`.
//
// Reads Fanny JSON reports and Cucumber Messages NDJSON from `--report-dir`,
// renders `cucumber.html`, appends a Markdown summary to `$GITHUB_STEP_SUMMARY`,
// emits GitHub Actions workflow-command annotations for failing/flaky steps,
// and writes step outputs to `$GITHUB_OUTPUT`.
//
// Uses only `dart:convert` and `dart:io` so it runs directly on any Flutter
// runner without `pub get`.
import 'dart:convert';
import 'dart:io';

class SourceLocation {
  const SourceLocation({required this.file, this.line});

  final String file;
  final int? line;
}

class FlowSourceIndex {
  FlowSourceIndex({
    required this.flows,
    required this.steps,
  });

  final Map<String, SourceLocation> flows;
  final Map<String, SourceLocation> steps;

  SourceLocation? locate(String flowId, String? stepId) {
    if (stepId != null && stepId.isNotEmpty) {
      final hit = steps['$flowId::$stepId'];
      if (hit != null) return hit;
    }
    return flows[flowId];
  }
}

class StepProblem {
  const StepProblem({
    required this.index,
    required this.id,
    required this.name,
    required this.action,
    required this.outcome,
    required this.error,
    this.selectorRepair,
  });

  final int index;
  final String id;
  final String name;
  final String action;
  final String outcome;
  final String error;
  final String? selectorRepair;
}

class SelectorRepairSummary {
  const SelectorRepairSummary({
    required this.flowId,
    required this.flowFile,
    required this.stepId,
    required this.stepIndex,
    required this.finder,
    required this.previousValue,
    required this.replacement,
    this.line,
  });

  final String flowId;
  final String flowFile;
  final String stepId;
  final int stepIndex;
  final String finder;
  final String previousValue;
  final String replacement;
  final int? line;
}

class FlowReportSummary {
  const FlowReportSummary({
    required this.flowId,
    required this.name,
    required this.status,
    required this.totalSteps,
    required this.passedSteps,
    required this.failedSteps,
    required this.blockedSteps,
    required this.skippedSteps,
    required this.flakySteps,
    required this.durationMs,
    required this.quarantined,
    required this.failures,
    required this.flaky,
  });

  final String flowId;
  final String name;
  final String status;
  final int totalSteps;
  final int passedSteps;
  final int failedSteps;
  final int blockedSteps;
  final int skippedSteps;
  final int flakySteps;
  final int durationMs;
  final bool quarantined;
  final List<StepProblem> failures;
  final List<StepProblem> flaky;

  bool get ok => status == 'completed' && failures.isEmpty;
}

Future<void> main(List<String> args) async {
  exitCode = runCiActionReport(args);
}

int runCiActionReport(List<String> args) {
  final reportDirPath = _option(args, 'report-dir')?.trim() ?? '';
  if (reportDirPath.isEmpty) {
    stderr.writeln('ci-action/report.dart: --report-dir is required.');
    return 2;
  }

  final reportDir = Directory(reportDirPath);
  if (!reportDir.existsSync()) {
    return 0;
  }

  final flowsDirPath = _option(args, 'flows-dir')?.trim() ?? '';
  final repoRoot = _option(args, 'repo-root')?.trim();
  final summaryFile = _option(args, 'summary-file')?.trim() ?? '';
  final githubOutput = _option(args, 'github-output')?.trim() ?? '';
  final mode = _option(args, 'mode')?.trim() ?? 'gate';
  final tags = _option(args, 'tags')?.trim() ?? '';
  final shard = _option(args, 'shard')?.trim() ?? '';
  final artifactName = _option(args, 'artifact-name')?.trim() ?? '';
  final quarantined = _csv(_option(args, 'quarantine'));
  final emitAnnotations = args.contains('--annotations');

  final ndjsonFile = File('${reportDir.path}/cucumber.ndjson');
  final htmlFile = File('${reportDir.path}/cucumber.html');
  var hasHtml = false;
  if (ndjsonFile.existsSync()) {
    final ndjson = ndjsonFile.readAsStringSync();
    if (ndjson.trim().isNotEmpty) {
      htmlFile.writeAsStringSync(cucumberNdjsonToHtml(ndjson));
      hasHtml = true;
    }
  }

  final junitFile = File('${reportDir.path}/junit.xml');
  final hasJunit = junitFile.existsSync();
  final repairsFile = File('${reportDir.path}/selector-repairs.json');
  final patchFile = File('${reportDir.path}/selector-repairs.patch');
  final repairs = loadSelectorRepairs(repairsFile);
  final hasPatch = patchFile.existsSync() && patchFile.lengthSync() > 0;

  final flows = loadFlowReports(reportDir, quarantined: quarantined);
  final sources = flowsDirPath.isNotEmpty
      ? indexFlowSources(Directory(flowsDirPath), repoRoot: repoRoot)
      : FlowSourceIndex(flows: const {}, steps: const {});

  if (emitAnnotations) {
    for (final line in buildAnnotations(
      flows,
      sources: sources,
      repairs: repairs,
    )) {
      stdout.writeln(line);
    }
  }

  if (summaryFile.isNotEmpty && (flows.isNotEmpty || repairs.isNotEmpty)) {
    final markdown = buildStepSummary(
      flows,
      mode: mode,
      tags: tags,
      shard: shard,
      artifactName: artifactName,
      hasHtml: hasHtml,
      hasJunit: hasJunit,
      repairs: repairs,
      hasRepairPatch: hasPatch,
    );
    File(summaryFile).writeAsStringSync(
      '$markdown\n',
      mode: FileMode.append,
    );
  }

  if (githubOutput.isNotEmpty) {
    final passed = flows.where((f) => f.ok).length;
    final failed = flows.where((f) => !f.ok && !f.quarantined).length;
    final flaky = flows.fold<int>(0, (sum, f) => sum + f.flakySteps);
    final out = StringBuffer()
      ..writeln('passed=$passed')
      ..writeln('failed=$failed')
      ..writeln('flaky=$flaky')
      ..writeln('repaired-count=${repairs.length}')
      ..writeln(
        'repair-patch=${hasPatch ? _posix(patchFile.path) : ''}',
      )
      ..writeln('html-report=${hasHtml ? _posix(htmlFile.path) : ''}')
      ..writeln('junit-report=${hasJunit ? _posix(junitFile.path) : ''}');
    File(githubOutput).writeAsStringSync(
      out.toString(),
      mode: FileMode.append,
    );
  }

  return 0;
}

/// Reads `selector-repairs.json` written by the gate or `fanny_ci`.
List<SelectorRepairSummary> loadSelectorRepairs(File file) {
  if (!file.existsSync()) return const [];
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) return const [];
    final list = decoded['repairs'];
    if (list is! List) return const [];
    final out = <SelectorRepairSummary>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final map = raw.cast<String, Object?>();
      final flowId = '${map['flowId'] ?? ''}';
      final flowFile = '${map['flowFile'] ?? ''}';
      final previous = '${map['previousValue'] ?? ''}';
      final replacement = '${map['replacement'] ?? ''}';
      if (flowId.isEmpty || flowFile.isEmpty || replacement.isEmpty) continue;
      out.add(
        SelectorRepairSummary(
          flowId: flowId,
          flowFile: flowFile,
          stepId: '${map['stepId'] ?? ''}',
          stepIndex: (map['stepIndex'] as num?)?.toInt() ?? 0,
          finder: '${map['finder'] ?? ''}',
          previousValue: previous,
          replacement: replacement,
          line: (map['line'] as num?)?.toInt(),
        ),
      );
    }
    return out;
  } on FormatException {
    return const [];
  }
}

/// Scans `*.json` files under [flowsDir] to map flow/step ids to file + line.
FlowSourceIndex indexFlowSources(Directory flowsDir, {String? repoRoot}) {
  final flowMap = <String, SourceLocation>{};
  final stepMap = <String, SourceLocation>{};
  if (!flowsDir.existsSync()) {
    return FlowSourceIndex(flows: flowMap, steps: stepMap);
  }

  final rootPrefix = repoRoot == null || repoRoot.isEmpty
      ? null
      : _normalizePrefix(repoRoot);

  final files =
      flowsDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final raw = file.readAsStringSync();
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      continue;
    }

    final flowEntries = <Map<String, Object?>>[];
    if (decoded is Map) {
      final map = decoded.cast<String, Object?>();
      final list = map['flows'];
      if (list is List) {
        for (final entry in list) {
          if (entry is Map) flowEntries.add(entry.cast<String, Object?>());
        }
      } else if (map['id'] is String && map['steps'] is List) {
        flowEntries.add(map);
      }
    }
    if (flowEntries.isEmpty) continue;

    final relPath = _relativePath(file.path, rootPrefix);
    final lines = const LineSplitter().convert(raw);

    for (final entry in flowEntries) {
      final flowId = entry['id'];
      if (flowId is! String || flowId.isEmpty) continue;
      final flowLine = _findIdLine(lines, flowId, startLine: 0);
      flowMap[flowId] = SourceLocation(file: relPath, line: flowLine);

      final steps = entry['steps'];
      if (steps is! List) continue;
      var cursor = flowLine ?? 1;
      for (final stepRaw in steps) {
        if (stepRaw is! Map) continue;
        final stepId = stepRaw['id'];
        if (stepId is! String || stepId.isEmpty) continue;
        final stepLine =
            _findIdLine(lines, stepId, startLine: cursor - 1) ??
            _findIdLine(lines, stepId, startLine: 0);
        if (stepLine != null) cursor = stepLine;
        stepMap['$flowId::$stepId'] = SourceLocation(
          file: relPath,
          line: stepLine ?? flowLine,
        );
      }
    }
  }

  return FlowSourceIndex(flows: flowMap, steps: stepMap);
}

int? _findIdLine(List<String> lines, String id, {required int startLine}) {
  final pattern = RegExp('"id"\\s*:\\s*"${RegExp.escape(id)}"');
  for (var i = startLine; i < lines.length; i++) {
    if (pattern.hasMatch(lines[i])) return i + 1;
  }
  return null;
}

/// Loads flow summaries from per-flow JSON files, falling back to `batch.json`.
List<FlowReportSummary> loadFlowReports(
  Directory reportDir, {
  Set<String> quarantined = const {},
}) {
  if (!reportDir.existsSync()) return const [];

  final jsonFiles =
      reportDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  final summaries = <FlowReportSummary>[];
  File? batchFile;

  for (final file in jsonFiles) {
    final name = _baseName(file.path);
    if (name == 'batch.json') {
      batchFile = file;
      continue;
    }
    final parsed = _parsePerFlowReport(file, quarantined: quarantined);
    if (parsed != null) summaries.add(parsed);
  }

  if (summaries.isEmpty && batchFile != null) {
    summaries.addAll(_parseBatchReport(batchFile, quarantined: quarantined));
  }

  summaries.sort((a, b) => a.flowId.compareTo(b.flowId));
  return summaries;
}

FlowReportSummary? _parsePerFlowReport(
  File file, {
  required Set<String> quarantined,
}) {
  final Map<String, Object?> json;
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) return null;
    json = decoded.cast<String, Object?>();
  } on FormatException {
    return null;
  }

  final flowRaw = json['flow'];
  final stepsRaw = json['steps'];
  if (flowRaw is! Map || stepsRaw is! List) return null;

  final flow = flowRaw.cast<String, Object?>();
  final flowId = '${flow['id'] ?? _baseName(file.path).replaceAll('.json', '')}';
  final name = '${flow['name'] ?? flowId}';
  final status = '${json['status'] ?? 'unknown'}';

  final failures = <StepProblem>[];
  final flaky = <StepProblem>[];
  var passed = 0;
  var failed = 0;
  var blocked = 0;
  var skipped = 0;
  var flakyCount = 0;
  var durationMs = 0;

  for (final raw in stepsRaw) {
    if (raw is! Map) continue;
    final step = raw.cast<String, Object?>();
    final outcome = '${step['outcome'] ?? step['status'] ?? 'unknown'}';
    durationMs += (step['durationMs'] as num?)?.toInt() ?? 0;

    switch (outcome) {
      case 'success':
        passed++;
      case 'failed':
        failed++;
      case 'blocked':
        blocked++;
      case 'skipped':
        skipped++;
      case 'flaky':
        flakyCount++;
    }

    if (outcome == 'failed' || outcome == 'blocked' || outcome == 'flaky') {
      final repairText = _formatSelectorRepair(step['selectorRepair']);
      final problem = StepProblem(
        index: (step['index'] as num?)?.toInt() ?? 0,
        id: '${step['id'] ?? ''}',
        name: '${step['name'] ?? ''}',
        action: '${step['action'] ?? ''}',
        outcome: outcome,
        error: '${step['error'] ?? ''}',
        selectorRepair: repairText,
      );
      if (outcome == 'flaky') {
        flaky.add(problem);
      } else {
        failures.add(problem);
      }
    }
  }

  return FlowReportSummary(
    flowId: flowId,
    name: name,
    status: status,
    totalSteps: stepsRaw.length,
    passedSteps: passed,
    failedSteps: failed,
    blockedSteps: blocked,
    skippedSteps: skipped,
    flakySteps: flakyCount,
    durationMs: durationMs,
    quarantined: quarantined.contains(flowId),
    failures: failures,
    flaky: flaky,
  );
}

List<FlowReportSummary> _parseBatchReport(
  File file, {
  required Set<String> quarantined,
}) {
  final Map<String, Object?> json;
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) return const [];
    json = decoded.cast<String, Object?>();
  } on FormatException {
    return const [];
  }

  final flowsRaw = json['flows'];
  if (flowsRaw is! List) return const [];

  final out = <FlowReportSummary>[];
  for (final raw in flowsRaw) {
    if (raw is! Map) continue;
    final row = raw.cast<String, Object?>();
    final flowId = '${row['flowId'] ?? ''}';
    if (flowId.isEmpty) continue;
    final summary = row['summary'] is Map
        ? (row['summary'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final failures = <StepProblem>[];
    for (final fRaw in (row['failures'] as List? ?? const [])) {
      if (fRaw is! Map) continue;
      final f = fRaw.cast<String, Object?>();
      failures.add(
        StepProblem(
          index: (f['index'] as num?)?.toInt() ?? 0,
          id: '${f['id'] ?? ''}',
          name: '${f['name'] ?? ''}',
          action: '${f['action'] ?? ''}',
          outcome: '${f['outcome'] ?? 'failed'}',
          error: '${f['error'] ?? ''}',
        ),
      );
    }
    out.add(
      FlowReportSummary(
        flowId: flowId,
        name: '${row['name'] ?? flowId}',
        status: '${row['status'] ?? 'unknown'}',
        totalSteps: (row['ran'] as num?)?.toInt() ??
            (row['steps'] as num?)?.toInt() ??
            0,
        passedSteps: (summary['success'] as num?)?.toInt() ?? 0,
        failedSteps: (summary['failed'] as num?)?.toInt() ?? 0,
        blockedSteps: (summary['blocked'] as num?)?.toInt() ?? 0,
        skippedSteps: (summary['skipped'] as num?)?.toInt() ?? 0,
        flakySteps: (summary['flaky'] as num?)?.toInt() ?? 0,
        durationMs: 0,
        quarantined: quarantined.contains(flowId),
        failures: failures,
        flaky: const [],
      ),
    );
  }
  return out;
}

String? _formatSelectorRepair(Object? raw) {
  if (raw is! Map) return null;
  final map = raw.cast<String, Object?>();
  final finder = map['finder'];
  final previous = map['previousValue'];
  final replacement = map['replacement'];
  if (finder == null || replacement == null) return null;
  return 'selector suggestion: $finder "$previous" -> "$replacement"';
}

/// Renders the Markdown body appended to `$GITHUB_STEP_SUMMARY`.
String buildStepSummary(
  List<FlowReportSummary> flows, {
  String mode = 'gate',
  String tags = '',
  String shard = '',
  String artifactName = '',
  bool hasHtml = false,
  bool hasJunit = false,
  List<SelectorRepairSummary> repairs = const [],
  bool hasRepairPatch = false,
}) {
  final passed = flows.where((f) => f.ok).length;
  final failed = flows.where((f) => !f.ok && !f.quarantined).length;
  final quarantinedFailed = flows.where((f) => !f.ok && f.quarantined).length;
  final flakySteps = flows.fold<int>(0, (sum, f) => sum + f.flakySteps);
  final totalMs = flows.fold<int>(0, (sum, f) => sum + f.durationMs);

  final buf = StringBuffer()
    ..writeln('## Fanny CI (`$mode`)')
    ..writeln();

  final filters = <String>[
    if (tags.isNotEmpty) 'tags: `$tags`',
    if (shard.isNotEmpty) 'shard: `$shard`',
  ];
  if (filters.isNotEmpty) {
    buf
      ..writeln('Filters: ${filters.join(' · ')}')
      ..writeln();
  }

  final stats = <String>[
    '**Passed:** $passed/${flows.length}',
    if (failed > 0) '**Failed:** $failed',
    if (quarantinedFailed > 0) '**Quarantined:** $quarantinedFailed',
    if (flakySteps > 0) '**Flaky steps:** $flakySteps',
    if (totalMs > 0) '**Duration:** ${_formatDuration(totalMs)}',
  ];
  buf
    ..writeln(stats.join(' | '))
    ..writeln()
    ..writeln('| Flow | Status | Steps | Flaky | Duration |')
    ..writeln('| --- | --- | ---: | ---: | ---: |');

  for (final flow in flows) {
    final statusLabel = flow.ok
        ? 'PASS'
        : (flow.quarantined ? 'QUARANTINED' : 'FAIL');
    final duration = flow.durationMs > 0
        ? _formatDuration(flow.durationMs)
        : '—';
    buf.writeln(
      '| `${_mdEscape(flow.flowId)}` | $statusLabel | '
      '${flow.passedSteps + flow.flakySteps}/${flow.totalSteps} | '
      '${flow.flakySteps} | $duration |',
    );
  }

  final withFailures = flows.where((f) => f.failures.isNotEmpty).toList();
  if (withFailures.isNotEmpty) {
    buf
      ..writeln()
      ..writeln('### Failures')
      ..writeln();
    for (final flow in withFailures) {
      final tag = flow.quarantined ? ' (quarantined)' : '';
      for (final step in flow.failures) {
        final msg = step.error.isEmpty ? 'no message' : step.error;
        buf.writeln(
          '- **`${flow.flowId}`$tag** step ${step.index} '
          '`${step.id}` (`${step.action}`): ${_mdEscape(msg)}',
        );
        if (step.selectorRepair != null) {
          buf.writeln('  - ${_mdEscape(step.selectorRepair!)}');
        }
      }
    }
  }

  final withFlaky = flows.where((f) => f.flaky.isNotEmpty).toList();
  if (withFlaky.isNotEmpty) {
    buf
      ..writeln()
      ..writeln('### Flaky steps')
      ..writeln();
    for (final flow in withFlaky) {
      for (final step in flow.flaky) {
        buf.writeln(
          '- **`${flow.flowId}`** step ${step.index} '
          '`${step.id}` (`${step.action}`) passed after retry',
        );
      }
    }
  }

  if (repairs.isNotEmpty) {
    buf
      ..writeln()
      ..writeln('### Selector repairs')
      ..writeln()
      ..writeln('| Flow file | Step | Old selector | New selector |')
      ..writeln('| --- | --- | --- | --- |');
    for (final repair in repairs) {
      final stepLabel = repair.stepId.isEmpty
          ? '${repair.stepIndex}'
          : '`${_mdEscape(repair.stepId)}`';
      buf.writeln(
        '| `${_mdEscape(repair.flowFile)}` | $stepLabel | '
        '`${_mdEscape(repair.finder)}` `${_mdEscape(repair.previousValue)}` | '
        '`${_mdEscape(repair.finder)}` `${_mdEscape(repair.replacement)}` |',
      );
    }
    if (hasRepairPatch) {
      buf
        ..writeln()
        ..writeln('Apply with: `git apply selector-repairs.patch`');
    }
  }

  final files = <String>[
    if (hasHtml) '`cucumber.html`',
    if (hasJunit) '`junit.xml`',
    if (hasHtml) '`cucumber.ndjson`',
    if (repairs.isNotEmpty) '`selector-repairs.json`',
    if (hasRepairPatch) '`selector-repairs.patch`',
  ];
  if (artifactName.isNotEmpty || files.isNotEmpty) {
    buf.writeln();
    final parts = <String>[
      if (artifactName.isNotEmpty) 'Artifact: `$artifactName`',
      if (files.isNotEmpty) 'Reports: ${files.join(', ')}',
    ];
    buf.writeln(parts.join(' · '));
  }

  return buf.toString();
}

/// Builds GitHub Actions workflow-command lines for failing and flaky steps.
List<String> buildAnnotations(
  List<FlowReportSummary> flows, {
  FlowSourceIndex? sources,
  List<SelectorRepairSummary> repairs = const [],
}) {
  final lines = <String>[];

  for (final flow in flows) {
    for (final step in flow.failures) {
      final level = flow.quarantined ? 'warning' : 'error';
      final loc = sources?.locate(flow.flowId, step.id);
      final prefix = flow.quarantined ? 'Fanny (quarantined)' : 'Fanny';
      final title = '$prefix: ${flow.flowId} step ${step.index} (${step.action})';
      final detail = StringBuffer()
        ..write(step.id.isNotEmpty ? '${step.id}: ' : '')
        ..write(step.error.isNotEmpty ? step.error : step.outcome);
      if (step.selectorRepair != null) {
        detail.write(' [${step.selectorRepair}]');
      }
      lines.add(
        _workflowCommand(
          level,
          title: title,
          message: detail.toString(),
          location: loc,
        ),
      );
    }

    for (final step in flow.flaky) {
      final loc = sources?.locate(flow.flowId, step.id);
      final title =
          'Fanny (flaky): ${flow.flowId} step ${step.index} (${step.action})';
      final detail = step.error.isNotEmpty
          ? 'passed after retry (${step.error})'
          : 'passed after retry';
      lines.add(
        _workflowCommand(
          'warning',
          title: title,
          message: detail,
          location: loc,
        ),
      );
    }
  }

  for (final repair in repairs) {
    lines.add(
      _workflowCommand(
        'notice',
        title: 'Selector repaired',
        message:
            '${repair.flowId} ${repair.finder} '
            '"${repair.previousValue}" -> "${repair.replacement}"',
        location: SourceLocation(file: repair.flowFile, line: repair.line),
      ),
    );
  }

  return lines;
}

String _workflowCommand(
  String level, {
  required String title,
  required String message,
  SourceLocation? location,
}) {
  final props = <String>[
    if (location != null) 'file=${_escapeProp(location.file)}',
    if (location?.line != null) 'line=${location!.line}',
    'title=${_escapeProp(title)}',
  ];
  return '::$level ${props.join(',')}::${_escapeData(message)}';
}

String _escapeData(String value) => value
    .replaceAll('%', '%25')
    .replaceAll('\r', '%0D')
    .replaceAll('\n', '%0A');

String _escapeProp(String value) => _escapeData(value)
    .replaceAll(':', '%3A')
    .replaceAll(',', '%2C');

/// Converts a Cucumber Messages NDJSON stream into a self-contained HTML page.
String cucumberNdjsonToHtml(String ndjson) {
  String? implVersion;
  String? runtime;

  // astNodeId -> keyword ("Given ", "When ", "Then ")
  final keywords = <String, String>{};
  // uri -> feature description
  final descriptions = <String, String>{};
  // pickleId -> pickle map
  final pickles = <String, Map<String, Object?>>{};
  // testCaseId -> {pickleId, steps: {testStepId -> pickleStepId}}
  final testCases = <String, _HtmlTestCase>{};
  // testCaseStartedId -> testCaseId
  final startedCases = <String, String>{};
  // ordered list of testCaseStartedId
  final runOrder = <String>[];
  // "$startedId::$testStepId" -> result
  final stepResults = <String, _HtmlStepResult>{};
  // "$startedId::$testStepId" -> attachments
  final attachments = <String, List<_HtmlAttachment>>{};

  for (final line in const LineSplitter().convert(ndjson)) {
    if (line.trim().isEmpty) continue;
    final Map<String, Object?> env;
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) continue;
      env = decoded.cast<String, Object?>();
    } on FormatException {
      continue;
    }

    if (env['meta'] is Map) {
      final meta = (env['meta'] as Map).cast<String, Object?>();
      final impl = meta['implementation'];
      if (impl is Map) {
        implVersion = '${impl['name'] ?? 'Fanny'} ${impl['version'] ?? ''}'.trim();
      }
      final rt = meta['runtime'];
      if (rt is Map && rt['name'] != null) {
        runtime = '${rt['name']}';
      }
    }

    if (env['gherkinDocument'] is Map) {
      final doc = (env['gherkinDocument'] as Map).cast<String, Object?>();
      final uri = '${doc['uri'] ?? ''}';
      final feature = doc['feature'];
      if (feature is Map) {
        final fMap = feature.cast<String, Object?>();
        final desc = '${fMap['description'] ?? ''}'.trim();
        if (uri.isNotEmpty && desc.isNotEmpty) descriptions[uri] = desc;
        for (final child in (fMap['children'] as List? ?? const [])) {
          if (child is! Map) continue;
          final scenario = child['scenario'];
          if (scenario is! Map) continue;
          for (final step in (scenario['steps'] as List? ?? const [])) {
            if (step is! Map) continue;
            final id = '${step['id'] ?? ''}';
            final kw = '${step['keyword'] ?? ''}';
            if (id.isNotEmpty) keywords[id] = kw;
          }
        }
      }
    }

    if (env['pickle'] is Map) {
      final pickle = (env['pickle'] as Map).cast<String, Object?>();
      final id = '${pickle['id'] ?? ''}';
      if (id.isNotEmpty) pickles[id] = pickle;
    }

    if (env['testCase'] is Map) {
      final tc = (env['testCase'] as Map).cast<String, Object?>();
      final id = '${tc['id'] ?? ''}';
      final pickleId = '${tc['pickleId'] ?? ''}';
      final stepMap = <String, String>{};
      final stepOrder = <String>[];
      for (final ts in (tc['testSteps'] as List? ?? const [])) {
        if (ts is! Map) continue;
        final tsId = '${ts['id'] ?? ''}';
        final psId = '${ts['pickleStepId'] ?? ''}';
        if (tsId.isNotEmpty) {
          stepMap[tsId] = psId;
          stepOrder.add(tsId);
        }
      }
      if (id.isNotEmpty) {
        testCases[id] = _HtmlTestCase(
          pickleId: pickleId,
          stepOrder: stepOrder,
          pickleStepByTestStep: stepMap,
        );
      }
    }

    if (env['testCaseStarted'] is Map) {
      final tcs = (env['testCaseStarted'] as Map).cast<String, Object?>();
      final id = '${tcs['id'] ?? ''}';
      final tcId = '${tcs['testCaseId'] ?? ''}';
      if (id.isNotEmpty && tcId.isNotEmpty) {
        startedCases[id] = tcId;
        runOrder.add(id);
      }
    }

    if (env['testStepFinished'] is Map) {
      final tsf = (env['testStepFinished'] as Map).cast<String, Object?>();
      final startedId = '${tsf['testCaseStartedId'] ?? ''}';
      final stepId = '${tsf['testStepId'] ?? ''}';
      final res = tsf['testStepResult'];
      if (res is Map) {
        final rMap = res.cast<String, Object?>();
        final dur = rMap['duration'] is Map
            ? _durationMs((rMap['duration'] as Map).cast<String, Object?>())
            : 0;
        stepResults['$startedId::$stepId'] = _HtmlStepResult(
          status: '${rMap['status'] ?? 'UNKNOWN'}',
          durationMs: dur,
          message: rMap['message'] as String?,
        );
      }
    }

    if (env['attachment'] is Map) {
      final att = (env['attachment'] as Map).cast<String, Object?>();
      final startedId = '${att['testCaseStartedId'] ?? ''}';
      final stepId = '${att['testStepId'] ?? ''}';
      final body = att['body'];
      if (body is String) {
        attachments.putIfAbsent('$startedId::$stepId', () => []).add(
          _HtmlAttachment(
            fileName: '${att['fileName'] ?? 'attachment'}',
            mediaType: '${att['mediaType'] ?? 'text/plain'}',
            encoding: '${att['contentEncoding'] ?? 'IDENTITY'}',
            body: body,
          ),
        );
      }
    }
  }

  var passedFlows = 0;
  var failedFlows = 0;
  var totalDurationMs = 0;
  final cards = StringBuffer();

  for (final startedId in runOrder) {
    final tcId = startedCases[startedId];
    final tc = tcId == null ? null : testCases[tcId];
    if (tc == null) continue;
    final pickle = pickles[tc.pickleId];
    final name = '${pickle?['name'] ?? tc.pickleId}';
    final uri = '${pickle?['uri'] ?? ''}';
    final description = descriptions[uri] ?? '';

    final pickleSteps = <String, Map<String, Object?>>{
      for (final raw in (pickle?['steps'] as List? ?? const []))
        if (raw is Map && raw['id'] != null)
          '${raw['id']}': raw.cast<String, Object?>(),
    };

    var flowFailed = false;
    var flowMs = 0;
    final stepsHtml = StringBuffer();

    for (final tsId in tc.stepOrder) {
      final psId = tc.pickleStepByTestStep[tsId] ?? '';
      final ps = pickleSteps[psId];
      final astIds = ps?['astNodeIds'] as List? ?? const [];
      final kw = astIds.isNotEmpty ? (keywords['${astIds.first}'] ?? '') : '';
      final text = '${ps?['text'] ?? tsId}';
      final res = stepResults['$startedId::$tsId'];
      final status = res?.status ?? 'UNKNOWN';
      final durMs = res?.durationMs ?? 0;
      flowMs += durMs;
      if (status != 'PASSED' && status != 'SKIPPED') flowFailed = true;

      final badgeClass = switch (status) {
        'PASSED' => 'pass',
        'FAILED' => 'fail',
        'SKIPPED' => 'skip',
        _ => 'warn',
      };

      stepsHtml.writeln(
        '      <li class="step step-$badgeClass">'
        '<div class="step-row">'
        '<span class="badge $badgeClass">${_htmlEscape(status)}</span>'
        '<span class="kw">${_htmlEscape(kw)}</span>'
        '<span class="text">${_htmlEscape(text)}</span>'
        '<span class="dur">${_formatDuration(durMs)}</span>'
        '</div>',
      );

      if (res?.message != null && res!.message!.isNotEmpty) {
        stepsHtml.writeln(
          '        <pre class="error">${_htmlEscape(res.message!)}</pre>',
        );
      }

      final stepAtts = attachments['$startedId::$tsId'] ?? const [];
      for (final att in stepAtts) {
        if (att.mediaType.startsWith('image/') &&
            att.encoding.toUpperCase() == 'BASE64') {
          stepsHtml.writeln(
            '        <figure class="shot">'
            '<figcaption>${_htmlEscape(att.fileName)}</figcaption>'
            '<img alt="${_htmlEscape(att.fileName)}" '
            'src="data:${_htmlEscape(att.mediaType)};base64,${_htmlEscape(att.body)}" />'
            '</figure>',
          );
        } else {
          final content = att.encoding.toUpperCase() == 'BASE64'
              ? utf8.decode(base64Decode(att.body), allowMalformed: true)
              : att.body;
          stepsHtml.writeln(
            '        <details class="att">'
            '<summary>${_htmlEscape(att.fileName)}</summary>'
            '<pre>${_htmlEscape(content)}</pre>'
            '</details>',
          );
        }
      }

      stepsHtml.writeln('      </li>');
    }

    totalDurationMs += flowMs;
    if (flowFailed) {
      failedFlows++;
    } else {
      passedFlows++;
    }

    final flowClass = flowFailed ? 'fail' : 'pass';
    final openAttr = flowFailed ? ' open' : '';
    cards
      ..writeln('  <details class="flow flow-$flowClass"$openAttr>')
      ..writeln(
        '    <summary>'
        '<span class="badge $flowClass">${flowFailed ? 'FAILED' : 'PASSED'}</span>'
        '<span class="flow-name">${_htmlEscape(name)}</span>'
        '<span class="flow-meta">${tc.stepOrder.length} steps · ${_formatDuration(flowMs)}</span>'
        '</summary>',
      );
    if (description.isNotEmpty) {
      cards.writeln('    <p class="desc">${_htmlEscape(description)}</p>');
    }
    cards
      ..writeln('    <ol class="steps">')
      ..write(stepsHtml)
      ..writeln('    </ol>')
      ..writeln('  </details>');
  }

  final totalFlows = passedFlows + failedFlows;
  final metaLine = [
    if (implVersion != null && implVersion.isNotEmpty) implVersion,
    if (runtime != null && runtime.isNotEmpty) runtime,
  ].join(' · ');

  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Fanny CI Report</title>
  <style>
    :root { --bg: #0f1115; --card: #171a21; --border: #262b36; --text: #e6e9ef; --muted: #9aa3b2; --pass: #2ea043; --fail: #f85149; --skip: #6e7681; --warn: #d29922; }
    * { box-sizing: border-box; }
    body { margin: 0; padding: 24px; background: var(--bg); color: var(--text); font: 14px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    header { max-width: 960px; margin: 0 auto 20px; display: flex; justify-content: space-between; align-items: baseline; flex-wrap: wrap; gap: 8px; }
    h1 { margin: 0; font-size: 20px; }
    .meta { color: var(--muted); font-size: 13px; }
    .stats { max-width: 960px; margin: 0 auto 20px; display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 12px; }
    .stat { background: var(--card); border: 1px solid var(--border); border-radius: 8px; padding: 12px 16px; }
    .stat .label { color: var(--muted); font-size: 12px; text-transform: uppercase; letter-spacing: .04em; }
    .stat .val { font-size: 22px; font-weight: 600; margin-top: 2px; }
    .stat.pass .val { color: var(--pass); }
    .stat.fail .val { color: var(--fail); }
    main { max-width: 960px; margin: 0 auto; display: flex; flex-direction: column; gap: 10px; }
    details.flow { background: var(--card); border: 1px solid var(--border); border-radius: 8px; overflow: hidden; }
    details.flow.flow-fail { border-color: rgba(248, 81, 73, 0.5); }
    details.flow > summary { list-style: none; cursor: pointer; padding: 12px 16px; display: flex; align-items: center; gap: 10px; }
    details.flow > summary::-webkit-details-marker { display: none; }
    .flow-name { font-weight: 600; flex: 1; }
    .flow-meta { color: var(--muted); font-size: 12px; }
    .desc { margin: 0 16px 8px; color: var(--muted); font-size: 13px; }
    .steps { list-style: none; margin: 0; padding: 0 16px 14px; display: flex; flex-direction: column; gap: 6px; }
    .step { border-top: 1px solid var(--border); padding-top: 8px; }
    .step-row { display: flex; align-items: baseline; gap: 8px; }
    .kw { color: var(--muted); font-weight: 600; }
    .text { flex: 1; }
    .dur { color: var(--muted); font-size: 12px; font-variant-numeric: tabular-nums; }
    .badge { display: inline-block; padding: 1px 7px; border-radius: 999px; font-size: 11px; font-weight: 600; text-transform: uppercase; color: #fff; }
    .badge.pass { background: var(--pass); }
    .badge.fail { background: var(--fail); }
    .badge.skip { background: var(--skip); }
    .badge.warn { background: var(--warn); color: #111; }
    pre { margin: 8px 0 0; padding: 10px 12px; background: #0b0d11; border: 1px solid var(--border); border-radius: 6px; overflow-x: auto; font-size: 12px; white-space: pre-wrap; word-break: break-word; }
    pre.error { border-color: rgba(248, 81, 73, 0.45); color: #ffb4ae; }
    figure.shot { margin: 8px 0 0; }
    figure.shot figcaption { color: var(--muted); font-size: 12px; margin-bottom: 4px; }
    figure.shot img { max-width: 100%; max-height: 480px; border: 1px solid var(--border); border-radius: 6px; }
    details.att { margin-top: 8px; }
    details.att summary { cursor: pointer; color: var(--muted); font-size: 12px; }
  </style>
</head>
<body>
  <header>
    <h1>Fanny CI Report</h1>
    <span class="meta">${_htmlEscape(metaLine)}</span>
  </header>
  <section class="stats">
    <div class="stat"><div class="label">Flows</div><div class="val">$totalFlows</div></div>
    <div class="stat pass"><div class="label">Passed</div><div class="val">$passedFlows</div></div>
    <div class="stat fail"><div class="label">Failed</div><div class="val">$failedFlows</div></div>
    <div class="stat"><div class="label">Duration</div><div class="val">${_formatDuration(totalDurationMs)}</div></div>
  </section>
  <main>
$cards  </main>
</body>
</html>
''';
}

class _HtmlTestCase {
  const _HtmlTestCase({
    required this.pickleId,
    required this.stepOrder,
    required this.pickleStepByTestStep,
  });

  final String pickleId;
  final List<String> stepOrder;
  final Map<String, String> pickleStepByTestStep;
}

class _HtmlStepResult {
  const _HtmlStepResult({
    required this.status,
    required this.durationMs,
    this.message,
  });

  final String status;
  final int durationMs;
  final String? message;
}

class _HtmlAttachment {
  const _HtmlAttachment({
    required this.fileName,
    required this.mediaType,
    required this.encoding,
    required this.body,
  });

  final String fileName;
  final String mediaType;
  final String encoding;
  final String body;
}

int _durationMs(Map<String, Object?> duration) {
  final seconds = (duration['seconds'] as num?)?.toInt() ?? 0;
  final nanos = (duration['nanos'] as num?)?.toInt() ?? 0;
  return seconds * 1000 + (nanos ~/ 1000000);
}

String _formatDuration(int ms) {
  if (ms < 1000) return '${ms}ms';
  final seconds = ms / 1000.0;
  if (seconds < 60) return '${seconds.toStringAsFixed(1)}s';
  final mins = ms ~/ 60000;
  final rem = ((ms % 60000) / 1000.0).toStringAsFixed(1);
  return '${mins}m ${rem}s';
}

String _htmlEscape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _mdEscape(String value) => value
    .replaceAll('|', r'\|')
    .replaceAll('\r\n', ' ')
    .replaceAll('\n', ' ')
    .replaceAll('\r', ' ');

String _posix(String path) => path.replaceAll(r'\', '/');

String _baseName(String path) {
  final normalized = _posix(path);
  final slash = normalized.lastIndexOf('/');
  return slash == -1 ? normalized : normalized.substring(slash + 1);
}

String _normalizePrefix(String root) {
  var p = _posix(root);
  while (p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return p;
}

String _relativePath(String filePath, String? rootPrefix) {
  var p = _posix(filePath);
  if (rootPrefix != null && p.startsWith('$rootPrefix/')) {
    p = p.substring(rootPrefix.length + 1);
  }
  while (p.startsWith('./')) {
    p = p.substring(2);
  }
  return p;
}

String? _option(List<String> args, String name) {
  String? found;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--$name' && i + 1 < args.length) {
      found = args[i + 1];
    }
    if (args[i].startsWith('--$name=')) {
      found = args[i].substring(name.length + 3);
    }
  }
  return found;
}

Set<String> _csv(String? raw) => (raw ?? '')
    .split(',')
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toSet();
