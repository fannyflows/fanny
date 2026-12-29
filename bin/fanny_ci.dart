// Runs the Run All catalog against a live build over the Dart VM Service.
//
//   dart run fanny:fanny_ci --vm-service-uri <uri> [options]
//   dart run fanny:fanny_ci --vm-service-uri-file <path> [options]
//
// Exit codes: 0 all passed, 1 run failed, 2 usage error.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../tool/fanny_run_plans.dart';
import '../tool/fanny_service_client.dart';
import '../tool/selector_repair_ci.dart';

/// A flow as the catalog describes it.
class CatalogFlow {
  CatalogFlow(Map<String, Object?> json)
    : id = '${json['id']}',
      hidden = json['hidden'] == true,
      mutates = json['mutates'] == true,
      excludeFromRunAll = json['excludeFromRunAll'] == true,
      steps = (json['steps'] as num?)?.toInt() ?? 0,
      tags = _tags(json['tags']);

  final String id;
  final bool hidden;
  final bool mutates;
  final bool excludeFromRunAll;
  final int steps;
  final List<String> tags;

  /// What the HUD's **Run All** would run.
  bool get inRunAll => !hidden && !excludeFromRunAll;

  bool hasAllTags(Iterable<String> required) {
    if (required.isEmpty) return true;
    final have = tags.toSet();
    return required.every(have.contains);
  }

  static List<String> _tags(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final entry in raw)
        if (entry != null && '$entry'.trim().isNotEmpty) '$entry'.trim(),
    ];
  }
}

/// What a finished run says about itself.
class RunOutcome {
  RunOutcome({
    required this.status,
    required this.failures,
    this.seconds = 0,
    this.flaky = 0,
    this.steps = const [],
  });

  final String status;
  final List<String> failures;
  final int seconds;
  final int flaky;
  final List<HistoryStep> steps;

  bool get ok => status == 'completed' && failures.isEmpty;
}

/// Parsed CLI flags for [runFannyCi].
class FannyCiOptions {
  FannyCiOptions({
    required this.vmServiceUri,
    this.only = const {},
    this.tags = const {},
    this.excludeTags = const {},
    this.quarantine = const {},
    this.shard,
    this.timeout = const Duration(seconds: 180),
    this.reportDir,
    this.junit = false,
    this.cucumber = false,
    this.failOnFlaky = false,
    this.failOnRepair = false,
    this.applyRepairs = false,
    this.repairPatch,
    this.seed,
    this.plan,
    this.plansPath = 'fanny.plans.json',
    this.historyPath,
    this.watch = false,
    this.flowsDir = 'assets/dev_flows',
  });

  final String vmServiceUri;
  final Set<String> only;
  final Set<String> tags;
  final Set<String> excludeTags;
  final Set<String> quarantine;
  final (int, int)? shard;
  final Duration timeout;
  final String? reportDir;
  final bool junit;
  final bool cucumber;
  final bool failOnFlaky;
  final bool failOnRepair;
  final bool applyRepairs;
  final String? repairPatch;
  final int? seed;
  final String? plan;
  final String plansPath;
  final String? historyPath;
  final bool watch;
  final String flowsDir;
}

const _usage = '''
Runs Fanny flows against a live app over the Dart VM Service.

  dart run fanny:fanny_ci --vm-service-uri <uri> [options]
  dart run fanny:fanny_ci --vm-service-uri-file <path> [options]

Options:
  --vm-service-uri <uri>        VM Service URI printed by `flutter run`
  --vm-service-uri-file <path>  file whose first line is the URI
  --only <id,id>                run only these flow ids
  --tag <tag,tag>               run only flows that carry every listed tag
  --exclude-tag <tag,tag>       skip flows that carry any listed tag
  --quarantine <id,id>          run these flows; their failures and retries
                                do not fail the build
  --plan <name>                 use a named plan from the plans file
  --plans <path>                plans file (default: fanny.plans.json)
  --shard <i/n>                 run 1-based shard i of n (round-robin)
  --timeout <seconds>           per-flow budget (default: 180)
  --report-dir <path>           write JSON (and optional JUnit/Cucumber) here
  --junit                       write consolidated junit.xml under --report-dir
  --cucumber                    write cucumber.ndjson under --report-dir,
                                and extract before/after PNGs and requests.sh
  --fail-on-flaky               exit 1 when any step passed only after retry
  --repair-patch <path>         write selector-repairs.patch here (default:
                                <report-dir>/selector-repairs.patch)
  --apply-repairs               write repaired finders into the flow JSON files
  --fail-on-repair              exit 1 when any failed step suggested a repair
  --seed <int>                  reuse this seed for every flow's \$random.* values
  --history <path>              append run summaries and flag steps that look flaky
  --watch                       re-run matching flows when the flow directory
                                or plans file changes; stop with Ctrl-C
  --flows-dir <path>            directory --watch observes (default: assets/dev_flows);
                                also used to resolve repair targets

Exit codes: 0 passed, 1 failed, 2 usage error.''';

Future<void> main(List<String> args) async {
  exitCode = await runFannyCi(args);
}

/// Entry used by tests and by [main].
Future<int> runFannyCi(List<String> args) async {
  if (args.contains('-h') || args.contains('--help')) {
    stdout.writeln(_usage);
    return 0;
  }

  final parsed = parseFannyCiArgs(args);
  if (parsed is String) {
    stderr.writeln(parsed);
    stderr.writeln(_usage);
    return 2;
  }
  final planned = applyPlan(parsed as FannyCiOptions, args);
  if (planned is String) {
    stderr.writeln(planned);
    return 2;
  }
  final options = planned as FannyCiOptions;
  if (!options.watch) return _gate(options);
  return _watch(options);
}

/// Returns [FannyCiOptions] or an error message.
Object parseFannyCiArgs(List<String> args) {
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final only = _csvOptions(args, 'only');
  final tags = _csvOptions(args, 'tag');
  final excludeTags = _csvOptions(args, 'exclude-tag');
  final quarantine = _csvOptions(args, 'quarantine');
  final plan = _option(args, 'plan');
  final plansPath = _option(args, 'plans') ?? 'fanny.plans.json';
  final historyPath = _option(args, 'history');
  final flowsDir = _option(args, 'flows-dir') ?? 'assets/dev_flows';
  final shardRaw = _option(args, 'shard');
  (int, int)? shard;
  if (shardRaw != null && shardRaw.trim().isNotEmpty) {
    shard = _parseShard(shardRaw);
    if (shard == null) {
      return '--shard must be "i/n" with 1 <= i <= n, got "$shardRaw".';
    }
  }
  final reportDir = _option(args, 'report-dir');
  final repairPatch = _option(args, 'repair-patch');
  final timeoutRaw = _option(args, 'timeout');
  final timeoutSecs = int.tryParse(timeoutRaw ?? '') ?? 180;
  if (timeoutRaw != null && int.tryParse(timeoutRaw) == null) {
    return '--timeout needs an integer number of seconds.';
  }
  final seedRaw = _option(args, 'seed');
  int? seed;
  if (seedRaw != null) {
    seed = int.tryParse(seedRaw);
    if (seed == null) return '--seed needs an integer.';
  }

  var uri = _option(args, 'vm-service-uri');
  final uriFile = _option(args, 'vm-service-uri-file');
  if (uri != null && uriFile != null) {
    return 'Pass either --vm-service-uri or --vm-service-uri-file, not both.';
  }
  if (uriFile != null) {
    final file = File(uriFile);
    if (!file.existsSync()) {
      return 'No VM Service URI file at "$uriFile".';
    }
    final line = file
        .readAsLinesSync()
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (line.isEmpty) {
      return 'VM Service URI file "$uriFile" is empty.';
    }
    uri = line;
  }
  if (uri == null && positional.isNotEmpty) {
    uri = positional.first;
  }
  if (uri == null || uri.isEmpty) {
    return 'Pass --vm-service-uri <uri> or --vm-service-uri-file <path>.';
  }

  final unknown = _unknownFlags(args, const {
    'vm-service-uri',
    'vm-service-uri-file',
    'only',
    'tag',
    'exclude-tag',
    'quarantine',
    'plan',
    'plans',
    'shard',
    'timeout',
    'report-dir',
    'junit',
    'cucumber',
    'fail-on-flaky',
    'fail-on-repair',
    'apply-repairs',
    'repair-patch',
    'seed',
    'history',
    'watch',
    'flows-dir',
    'help',
    'h',
  });
  if (unknown.isNotEmpty) {
    return 'Unknown option: ${unknown.first}';
  }

  if (args.contains('--junit') && reportDir == null) {
    return '--junit needs --report-dir.';
  }
  if (args.contains('--cucumber') && reportDir == null) {
    return '--cucumber needs --report-dir.';
  }
  if (repairPatch != null && reportDir == null) {
    return '--repair-patch needs --report-dir.';
  }
  if (args.contains('--apply-repairs') && reportDir == null) {
    return '--apply-repairs needs --report-dir.';
  }
  if (args.contains('--fail-on-repair') && reportDir == null) {
    return '--fail-on-repair needs --report-dir.';
  }

  if (plan != null && plan.trim().isEmpty) {
    return '--plan needs a plan name.';
  }
  if (historyPath != null && historyPath.trim().isEmpty) {
    return '--history needs a file path.';
  }
  if (repairPatch != null && repairPatch.trim().isEmpty) {
    return '--repair-patch needs a file path.';
  }

  return FannyCiOptions(
    vmServiceUri: uri,
    only: only,
    tags: tags,
    excludeTags: excludeTags,
    quarantine: quarantine,
    shard: shard,
    timeout: Duration(seconds: timeoutSecs),
    reportDir: reportDir,
    junit: args.contains('--junit'),
    cucumber: args.contains('--cucumber'),
    failOnFlaky: args.contains('--fail-on-flaky'),
    failOnRepair: args.contains('--fail-on-repair'),
    applyRepairs: args.contains('--apply-repairs'),
    repairPatch: repairPatch?.trim(),
    seed: seed,
    plan: plan?.trim(),
    plansPath: plansPath,
    historyPath: historyPath,
    watch: args.contains('--watch'),
    flowsDir: flowsDir,
  );
}

/// Applies a named plan. Explicit CLI values replace the plan's values.
Object applyPlan(FannyCiOptions options, List<String> args) {
  final name = options.plan;
  if (name == null) return options;
  final resolved = resolveFlowPlan(options.plansPath, name);
  if (resolved is String) return resolved;
  final plan = resolved as FlowPlan;
  final shardRaw = _hasFlag(args, 'shard') ? null : plan.shard;
  var shard = options.shard;
  if (shardRaw != null && shardRaw.trim().isNotEmpty) {
    shard = _parseShard(shardRaw);
    if (shard == null) {
      return 'Plan "$name" shard must be "i/n" with 1 <= i <= n, got "$shardRaw".';
    }
  }
  return FannyCiOptions(
    vmServiceUri: options.vmServiceUri,
    only: _hasFlag(args, 'only') ? options.only : plan.only,
    tags: _hasFlag(args, 'tag') ? options.tags : plan.tags,
    excludeTags: _hasFlag(args, 'exclude-tag')
        ? options.excludeTags
        : plan.excludeTags,
    quarantine: options.quarantine,
    shard: shard,
    timeout: options.timeout,
    reportDir: options.reportDir,
    junit: options.junit,
    cucumber: options.cucumber,
    failOnFlaky: options.failOnFlaky,
    failOnRepair: options.failOnRepair,
    applyRepairs: options.applyRepairs,
    repairPatch: options.repairPatch,
    seed: options.seed,
    plan: options.plan,
    plansPath: options.plansPath,
    historyPath: options.historyPath,
    watch: options.watch,
    flowsDir: options.flowsDir,
  );
}

Future<int> _gate(FannyCiOptions options) async {
  final ServiceClient client;
  try {
    client = await ServiceClient.connect(wsUri(options.vmServiceUri));
  } on SocketException catch (error) {
    stderr.writeln(
      'cannot reach ${options.vmServiceUri}: '
      '${error.osError?.message ?? error}\n'
      'Is `flutter run` still up? Its URI changes every run.',
    );
    return 1;
  }
  try {
    final isolateId = await client.mainIsolate();
    stdout.writeln('→ isolate $isolateId');

    if (!await _awaitApp(client, isolateId)) {
      stderr.writeln(
        'ext.fanny.* never answered with a screen. Either the host does not '
        'call registerFannyServiceExtensions(), or the app has not painted '
        'its first frame yet.',
      );
      return 1;
    }

    final catalog = await client.extension('catalog', isolateId, const {});
    if (catalog['ok'] != true) {
      stderr.writeln('catalog failed: ${catalog['error']}');
      return 1;
    }
    final flows = [
      for (final raw in (catalog['flows'] as List? ?? const []))
        CatalogFlow((raw as Map).cast<String, Object?>()),
    ];
    final selected = [
      for (final flow in flows)
        if (flow.inRunAll)
          if (options.only.isEmpty || options.only.contains(flow.id))
            if (flowMatchesTags(
              flow.tags,
              require: options.tags,
              exclude: options.excludeTags,
            ))
              flow,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final runnable = switch (options.shard) {
      (final index, final total) => [
        for (var i = 0; i < selected.length; i++)
          if (i % total == index - 1) selected[i],
      ],
      null => selected,
    };

    if (selected.isEmpty) {
      stderr.writeln(
        'nothing to run: the build reports ${flows.length} flow(s)'
        '${options.only.isEmpty ? '' : ', none of them in --only'}'
        '${options.tags.isEmpty ? '' : ', none matching --tag'}'
        '${options.excludeTags.isEmpty ? '' : ', none left after --exclude-tag'}'
        '${options.plan == null ? '' : ', none matching --plan ${options.plan}'}',
      );
      return 1;
    }
    if (runnable.isEmpty) {
      final (index, total) = options.shard!;
      stdout.writeln(
        '→ shard $index/$total has 0 of ${selected.length} runnable flow(s)',
      );
      return 0;
    }
    stdout.writeln(
      '→ ${runnable.length} of ${flows.length} flows are in Run All\n',
    );

    final reportDir = options.reportDir;
    if (reportDir != null) Directory(reportDir).createSync(recursive: true);

    final broken = <String, RunOutcome>{};
    final junitDocs = <String>[];
    final historyRuns = <HistoryRun>[];
    var flakyCount = 0;
    final quarantinedBroken = <String>[];
    for (final flow in runnable) {
      final outcome = await _runFlow(
        client,
        isolateId,
        flow,
        budget: options.timeout,
        reportDir: reportDir,
        junit: options.junit,
        junitDocs: junitDocs,
        seed: options.seed,
      );
      final quarantined = options.quarantine.contains(flow.id);
      if (!quarantined) flakyCount += outcome.flaky;
      historyRuns.add(
        HistoryRun(
          flowId: flow.id,
          status: outcome.status,
          steps: outcome.steps,
        ),
      );
      final badge = outcome.ok ? 'ok  ' : (quarantined ? 'QUAR' : 'FAIL');
      stdout.writeln(
        '$badge ${flow.id} '
        '(${flow.steps} steps, ${outcome.seconds}s)'
        '${outcome.ok ? '' : ' — ${outcome.status}'}'
        '${outcome.flaky > 0 ? ' · ${outcome.flaky} flaky' : ''}',
      );
      for (final failure in outcome.failures) {
        stdout.writeln('       $failure');
      }
      if (!outcome.ok) {
        if (quarantined) {
          quarantinedBroken.add(flow.id);
        } else {
          broken[flow.id] = outcome;
        }
      }
    }

    if (options.junit && reportDir != null && junitDocs.isNotEmpty) {
      File(
        '$reportDir/junit.xml',
      ).writeAsStringSync(mergeJunitDocuments(junitDocs));
      stdout.writeln('→ junit.xml (${junitDocs.length} suite(s))');
    }

    if (options.cucumber && reportDir != null) {
      await _writeCucumber(client, isolateId, reportDir);
    }

    var repairCount = 0;
    if (reportDir != null) {
      final exported = exportSelectorRepairs(
        reportDir: reportDir,
        patchPath: options.repairPatch,
        flowsDir: options.flowsDir,
        apply: options.applyRepairs,
      );
      repairCount = exported.count;
      if (repairCount > 0) {
        stdout.writeln(
          '→ selector-repairs.json ($repairCount)'
          '${exported.patchPath == null ? '' : ' · ${exported.patchPath}'}'
          '${exported.applied ? ' · applied to flow files' : ''}',
        );
      }
    }

    stdout.writeln(
      '\n${runnable.length - broken.length - quarantinedBroken.length}'
      '/${runnable.length} passed'
      '${broken.isEmpty ? '' : ', failed: ${broken.keys.join(', ')}'}'
      '${quarantinedBroken.isEmpty ? '' : ', quarantined: ${quarantinedBroken.join(', ')}'}'
      '${flakyCount > 0 ? ', flaky steps: $flakyCount' : ''}'
      '${repairCount > 0 ? ', selector repairs: $repairCount' : ''}',
    );

    _reportHistory(options, historyRuns);

    if (broken.isNotEmpty) return 1;
    if (options.failOnFlaky && flakyCount > 0) {
      stderr.writeln(
        '--fail-on-flaky: $flakyCount step(s) passed only after retry.',
      );
      return 1;
    }
    if (options.failOnRepair && repairCount > 0) {
      stderr.writeln(
        '--fail-on-repair: $repairCount step(s) suggested a selector repair.',
      );
      return 1;
    }
    return 0;
  } on RpcError catch (error) {
    stderr.writeln('service error: ${error.message}');
    return 1;
  } finally {
    await client.close();
  }
}

Future<bool> _awaitApp(
  ServiceClient client,
  String isolateId, {
  Duration budget = const Duration(seconds: 60),
}) async {
  final watch = Stopwatch()..start();
  while (true) {
    try {
      final body = await client.extension('outline', isolateId, const {});
      final count = (body['count'] as num?)?.toInt() ?? 0;
      if (body['ok'] == true && count > 0) return true;
    } on RpcError {
      // Registration happens as the app boots.
    }
    if (watch.elapsed >= budget) return false;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

Future<RunOutcome> _runFlow(
  ServiceClient client,
  String isolateId,
  CatalogFlow flow, {
  required Duration budget,
  String? reportDir,
  required bool junit,
  required List<String> junitDocs,
  int? seed,
}) async {
  final watch = Stopwatch()..start();

  final started = await client.extension('run', isolateId, {
    'flowId': flow.id,
    if (flow.mutates) 'confirm': 'true',
    if (seed != null) 'seed': '$seed',
  });
  if (started['ok'] != true) {
    return RunOutcome(
      status: 'did not start',
      failures: ['${started['error']}'],
      seconds: watch.elapsed.inSeconds,
    );
  }

  final reached = await waitForRun(
    client,
    isolateId,
    flowId: flow.id,
    budget: budget,
  );
  if (reached == null) {
    await client.extension('close', isolateId, const {});
    return RunOutcome(
      status: 'still running after ${budget.inSeconds}s',
      failures: const [],
      seconds: watch.elapsed.inSeconds,
    );
  }

  final report = await client.extension('report', isolateId, {
    'format': 'json',
    'flowId': flow.id,
  });
  final body = report['report'];
  if (report['ok'] != true || body is! String) {
    return RunOutcome(
      status: 'no report',
      failures: ['${report['error'] ?? 'the report came back empty'}'],
      seconds: watch.elapsed.inSeconds,
    );
  }
  if (reportDir != null) {
    File('$reportDir/${flow.id}.json').writeAsStringSync(body);
  }

  if (junit && reportDir != null) {
    final junitReport = await client.extension('report', isolateId, {
      'format': 'junit',
      'flowId': flow.id,
    });
    final xml = junitReport['report'];
    if (junitReport['ok'] == true && xml is String) {
      junitDocs.add(xml);
    }
  }

  await client.extension('close', isolateId, const {});

  return readJsonReport(body, seconds: watch.elapsed.inSeconds);
}

Future<void> _writeCucumber(
  ServiceClient client,
  String isolateId,
  String reportDir,
) async {
  final report = await client.extension('report', isolateId, {
    'format': 'cucumber',
  });
  final body = report['report'];
  if (report['ok'] != true || body is! String) {
    stderr.writeln(
      'cucumber report unavailable: ${report['error'] ?? 'empty'}',
    );
    return;
  }
  final ndjsonPath = '$reportDir/cucumber.ndjson';
  File(ndjsonPath).writeAsStringSync(body);
  final written = writeCucumberEvidence(body, Directory(reportDir));
  stdout.writeln(
    '→ cucumber.ndjson'
    '${written.isEmpty ? '' : ' (+ ${written.length} evidence file(s))'}',
  );
}

/// Reads failed / flaky steps out of a JSON flow report.
RunOutcome readJsonReport(String body, {required int seconds}) {
  final Map<String, Object?> json;
  try {
    json = jsonDecode(body) as Map<String, Object?>;
  } on FormatException catch (error) {
    return RunOutcome(
      status: 'unreadable report',
      failures: ['$error'],
      seconds: seconds,
    );
  }

  final run = switch (json['flows']) {
    List(isNotEmpty: true) && final list =>
      (list.first as Map).cast<String, Object?>(),
    _ => json,
  };
  final failures = <String>[];
  final steps = <HistoryStep>[];
  var flaky = 0;
  for (final raw in (run['steps'] as List? ?? const [])) {
    final step = (raw as Map).cast<String, Object?>();
    final outcome = '${step['outcome'] ?? step['status']}';
    final stepId = '${step['id'] ?? ''}'.trim();
    if (stepId.isNotEmpty) {
      steps.add(HistoryStep(id: stepId, outcome: outcome));
    }
    if (outcome == 'flaky') flaky++;
    if (outcome == 'failed' || outcome == 'blocked') {
      failures.add(
        'step ${step['index'] ?? '?'} ${step['id']} (${step['action']}): '
        '$outcome — ${step['error'] ?? 'no message'}',
      );
    }
  }
  return RunOutcome(
    status: '${run['status'] ?? 'unknown'}',
    failures: failures,
    seconds: seconds,
    flaky: flaky,
    steps: steps,
  );
}

/// Writes Cucumber attachment payloads under [dir] and returns their paths.
List<String> writeCucumberEvidence(String ndjson, Directory dir) {
  final evidenceDir = Directory('${dir.path}/evidence')
    ..createSync(recursive: true);
  final written = <String>[];
  for (final line in const LineSplitter().convert(ndjson)) {
    if (line.trim().isEmpty) continue;
    final Map<String, Object?> envelope;
    try {
      envelope = jsonDecode(line) as Map<String, Object?>;
    } on FormatException {
      continue;
    }
    final attachment = envelope['attachment'];
    if (attachment is! Map) continue;
    final fileName = '${attachment['fileName'] ?? ''}'.trim();
    if (!_isEvidenceFile(fileName)) continue;
    final encoding = '${attachment['contentEncoding'] ?? 'IDENTITY'}';
    final body = attachment['body'];
    if (body is! String) continue;
    final target = File('${evidenceDir.path}/$fileName');
    if (encoding.toUpperCase() == 'BASE64') {
      target.writeAsBytesSync(base64Decode(body));
    } else {
      target.writeAsStringSync(body);
    }
    written.add(target.path);
  }
  return written;
}

bool _isEvidenceFile(String name) {
  if (name.isEmpty) return false;
  return name.endsWith('-before.png') ||
      name.endsWith('-after.png') ||
      name.endsWith('-requests.sh');
}

/// Combines one or more JUnit XML documents into a single `<testsuites>` doc.
String mergeJunitDocuments(List<String> documents) {
  final suitePattern = RegExp(
    r'  <testsuite\b([^>]*)>[\s\S]*?  </testsuite>',
    multiLine: true,
  );
  int attrInt(String attrs, String name) {
    final m = RegExp('$name="(\\d+)"').firstMatch(attrs);
    return m == null ? 0 : int.parse(m.group(1)!);
  }

  double attrDouble(String attrs, String name) {
    final m = RegExp('$name="([0-9.]+)"').firstMatch(attrs);
    return m == null ? 0.0 : double.parse(m.group(1)!);
  }

  var tests = 0;
  var failures = 0;
  var errors = 0;
  var skipped = 0;
  var time = 0.0;
  final suites = StringBuffer();

  for (final doc in documents) {
    for (final match in suitePattern.allMatches(doc)) {
      final attrs = match.group(1) ?? '';
      tests += attrInt(attrs, 'tests');
      failures += attrInt(attrs, 'failures');
      errors += attrInt(attrs, 'errors');
      skipped += attrInt(attrs, 'skipped');
      time += attrDouble(attrs, 'time');
      suites.writeln(match.group(0));
    }
  }

  final totalTime = time.toStringAsFixed(3);
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<testsuites tests="$tests" failures="$failures" '
      'errors="$errors" skipped="$skipped" time="$totalTime">',
    )
    ..write(suites)
    ..writeln('</testsuites>');
  return buffer.toString();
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

/// Every `--name value` and `--name=a,b`, including repeats.
Set<String> _csvOptions(List<String> args, String name) {
  final out = <String>{};
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--$name' && i + 1 < args.length) {
      out.addAll(csvParts(args[i + 1]));
    } else if (args[i].startsWith('--$name=')) {
      out.addAll(csvParts(args[i].substring(name.length + 3)));
    }
  }
  return out;
}

bool _hasFlag(List<String> args, String name) {
  return args.any((arg) => arg == '--$name' || arg.startsWith('--$name='));
}

void _reportHistory(FannyCiOptions options, List<HistoryRun> runs) {
  final path = options.historyPath;
  if (path == null) return;
  final previous = readRunHistory(path);
  appendRunHistory(path, runs);
  final flaky = detectFlakySteps([...previous, ...runs]);
  if (flaky.isEmpty) {
    stdout.writeln('→ history $path: no flaky steps in recent runs');
    return;
  }
  stdout.writeln('→ flaky steps in recent runs:');
  for (final step in flaky) {
    stdout.writeln('    ${step.flowId} / ${step.stepId}: ${step.reason}');
  }
  final reportDir = options.reportDir;
  if (reportDir != null) {
    File('$reportDir/flaky-history.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert([
        for (final step in flaky)
          {'flowId': step.flowId, 'stepId': step.stepId, 'reason': step.reason},
      ]),
    );
  }
}

/// Re-runs [_gate] after edits settle. Ctrl-C ends the watch with code 0.
Future<int> _watch(FannyCiOptions options) async {
  final flows = Directory(options.flowsDir);
  if (!flows.existsSync()) {
    stderr.writeln('--watch needs a flow directory at "${options.flowsDir}".');
    return 2;
  }

  var stop = false;
  final signals = ProcessSignal.sigint.watch().listen((_) {
    stop = true;
  });
  final debounce = WatchDebounce();
  final subs = <StreamSubscription<FileSystemEvent>>[
    flows.watch(recursive: true).listen((_) => debounce.note(DateTime.now())),
  ];
  final plans = File(options.plansPath);
  if (options.plan != null && plans.existsSync()) {
    subs.add(plans.watch().listen((_) => debounce.note(DateTime.now())));
  }

  stdout.writeln(
    '→ watching ${options.flowsDir}'
    '${options.plan == null ? '' : ' and ${options.plansPath}'}'
    ' (Ctrl-C to stop)',
  );
  var last = await _gate(options);
  try {
    while (!stop) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (stop) break;
      if (!debounce.takeReady(DateTime.now())) continue;
      stdout.writeln('\n→ change detected, running again\n');
      last = await _gate(options);
    }
  } finally {
    for (final sub in subs) {
      await sub.cancel();
    }
    await signals.cancel();
  }
  stdout.writeln('→ watch stopped');
  return stop ? 0 : last;
}

List<String> _unknownFlags(List<String> args, Set<String> known) {
  final unknown = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) continue;
    final body = arg.substring(2);
    if (body == 'help' || body == 'h') continue;
    final name = body.contains('=') ? body.split('=').first : body;
    if (known.contains(name)) {
      // Skip the value of `--flag value` forms.
      if (!body.contains('=') &&
          i + 1 < args.length &&
          !args[i + 1].startsWith('--') &&
          const {
            'vm-service-uri',
            'vm-service-uri-file',
            'only',
            'tag',
            'exclude-tag',
            'plan',
            'plans',
            'shard',
            'timeout',
            'report-dir',
            'history',
            'flows-dir',
          }.contains(name)) {
        i++;
      }
      continue;
    }
    unknown.add(arg);
  }
  return unknown;
}

(int, int)? _parseShard(String raw) {
  final parts = raw.trim().split('/');
  if (parts.length != 2) return null;
  final index = int.tryParse(parts[0].trim());
  final total = int.tryParse(parts[1].trim());
  if (index == null ||
      total == null ||
      total < 1 ||
      index < 1 ||
      index > total) {
    return null;
  }
  return (index, total);
}
