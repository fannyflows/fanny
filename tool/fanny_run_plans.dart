// Pure helpers for fanny_ci selection, named plans, run history, and watch
// debounce. No Flutter import, so the CLI and its tests stay on the Dart VM.
import 'dart:convert';
import 'dart:io';

/// Splits a comma-separated flag into trimmed, non-empty parts.
Set<String> csvParts(String? raw) {
  if (raw == null || raw.trim().isEmpty) return {};
  return {
    for (final part in raw.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  };
}

/// Whether [tags] satisfy include-all and exclude-any filters.
bool flowMatchesTags(
  Iterable<String> tags, {
  required Set<String> require,
  required Set<String> exclude,
}) {
  final have = tags.toSet();
  if (require.isNotEmpty && !require.every(have.contains)) return false;
  if (exclude.isNotEmpty && exclude.any(have.contains)) return false;
  return true;
}

/// One named entry in a plans file.
class FlowPlan {
  const FlowPlan({
    this.only = const {},
    this.tags = const {},
    this.excludeTags = const {},
    this.shard,
  });

  final Set<String> only;
  final Set<String> tags;
  final Set<String> excludeTags;
  final String? shard;
}

/// Reads `plans` from [path]. Returns the map or an error string.
Object loadFlowPlans(String path) {
  final file = File(path);
  if (!file.existsSync()) return 'No plans file at "$path".';
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    return 'Plans file "$path" is not JSON (${error.message}).';
  }
  if (decoded is! Map) return 'Plans file "$path" must be a JSON object.';
  final plans = decoded['plans'];
  if (plans is! Map) {
    return 'Plans file "$path" needs a "plans" object.';
  }
  final out = <String, FlowPlan>{};
  for (final entry in plans.entries) {
    final name = '${entry.key}'.trim();
    if (name.isEmpty) continue;
    final body = entry.value;
    if (body is! Map) {
      return 'Plan "$name" in "$path" must be an object.';
    }
    out[name] = FlowPlan(
      only: _stringSet(body['only']),
      tags: _stringSet(body['tags']),
      excludeTags: _stringSet(
        body['excludeTags'] ?? body['exclude-tags'] ?? body['exclude_tags'],
      ),
      shard: body['shard'] is String ? body['shard'] as String : null,
    );
  }
  return out;
}

/// Looks up [name]. Returns the plan or an error string.
Object resolveFlowPlan(String path, String name) {
  final loaded = loadFlowPlans(path);
  if (loaded is String) return loaded;
  final plans = loaded as Map<String, FlowPlan>;
  final plan = plans[name];
  if (plan == null) {
    final known = plans.keys.toList()..sort();
    return 'No plan named "$name" in "$path".'
        '${known.isEmpty ? '' : ' Known plans: ${known.join(', ')}.'}';
  }
  return plan;
}

Set<String> _stringSet(Object? raw) {
  if (raw is String) return csvParts(raw);
  if (raw is! List) return {};
  return {
    for (final entry in raw)
      if (entry != null && '$entry'.trim().isNotEmpty) '$entry'.trim(),
  };
}

/// One step outcome stored in the run history.
class HistoryStep {
  const HistoryStep({required this.id, required this.outcome});

  final String id;
  final String outcome;

  bool get passed => outcome == 'passed' || outcome == 'flaky';
  bool get failed => outcome == 'failed' || outcome == 'blocked';
}

/// One flow result appended to the history file.
class HistoryRun {
  const HistoryRun({
    required this.flowId,
    required this.status,
    required this.steps,
  });

  final String flowId;
  final String status;
  final List<HistoryStep> steps;

  Map<String, Object?> toJson() => {
    'flowId': flowId,
    'status': status,
    'steps': [
      for (final step in steps) {'id': step.id, 'outcome': step.outcome},
    ],
  };

  static HistoryRun? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final flowId = '${raw['flowId'] ?? ''}'.trim();
    if (flowId.isEmpty) return null;
    final steps = <HistoryStep>[];
    final rawSteps = raw['steps'];
    if (rawSteps is List) {
      for (final entry in rawSteps) {
        if (entry is! Map) continue;
        final id = '${entry['id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        steps.add(HistoryStep(id: id, outcome: '${entry['outcome'] ?? ''}'));
      }
    }
    return HistoryRun(
      flowId: flowId,
      status: '${raw['status'] ?? ''}',
      steps: steps,
    );
  }
}

/// Reads a JSONL history file. Missing files are an empty history.
List<HistoryRun> readRunHistory(String path) {
  final file = File(path);
  if (!file.existsSync()) return const [];
  final runs = <HistoryRun>[];
  for (final line in file.readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    try {
      final run = HistoryRun.fromJson(jsonDecode(line));
      if (run != null) runs.add(run);
    } on FormatException {
      continue;
    }
  }
  return runs;
}

/// Appends [runs] as JSON lines, creating the parent directory.
void appendRunHistory(String path, List<HistoryRun> runs) {
  if (runs.isEmpty) return;
  final file = File(path);
  file.parent.createSync(recursive: true);
  final sink = file.openSync(mode: FileMode.append);
  try {
    for (final run in runs) {
      sink.writeStringSync('${jsonEncode(run.toJson())}\n');
    }
  } finally {
    sink.closeSync();
  }
}

/// A step that looks unstable across recent history.
class FlakyStep {
  const FlakyStep({
    required this.flowId,
    required this.stepId,
    required this.reason,
  });

  final String flowId;
  final String stepId;
  final String reason;
}

/// Flags steps that both passed and failed in the last [window] runs of
/// their flow, or whose latest outcome passed only after retry.
List<FlakyStep> detectFlakySteps(List<HistoryRun> history, {int window = 20}) {
  final byFlow = <String, List<HistoryRun>>{};
  for (final run in history) {
    byFlow.putIfAbsent(run.flowId, () => []).add(run);
  }
  final found = <FlakyStep>[];
  final flowIds = byFlow.keys.toList()..sort();
  for (final flowId in flowIds) {
    final runs = byFlow[flowId]!;
    final recent = runs.length <= window
        ? runs
        : runs.sublist(runs.length - window);
    final outcomes = <String, List<String>>{};
    for (final run in recent) {
      for (final step in run.steps) {
        outcomes.putIfAbsent(step.id, () => []).add(step.outcome);
      }
    }
    final stepIds = outcomes.keys.toList()..sort();
    for (final stepId in stepIds) {
      final seen = outcomes[stepId]!;
      final passed = seen.any((o) => o == 'passed' || o == 'flaky');
      final failed = seen.any((o) => o == 'failed' || o == 'blocked');
      if (passed && failed) {
        found.add(
          FlakyStep(
            flowId: flowId,
            stepId: stepId,
            reason: 'passed and failed across recent runs',
          ),
        );
      } else if (seen.isNotEmpty && seen.last == 'flaky') {
        found.add(
          FlakyStep(
            flowId: flowId,
            stepId: stepId,
            reason: 'passed only after retry',
          ),
        );
      }
    }
  }
  return found;
}

/// Quiet-period debounce for filesystem watch events.
class WatchDebounce {
  WatchDebounce({this.quiet = const Duration(milliseconds: 400)});

  final Duration quiet;
  DateTime? _lastEvent;
  bool _pending = false;

  /// Records an edit at [now].
  void note(DateTime now) {
    _lastEvent = now;
    _pending = true;
  }

  /// True once after the quiet period that follows the latest edit.
  bool takeReady(DateTime now) {
    final last = _lastEvent;
    if (!_pending || last == null) return false;
    if (now.difference(last) < quiet) return false;
    _pending = false;
    return true;
  }
}
