// Runs the Run All catalog against a live build over the Dart VM Service.
//
//   dart run fanny:fanny_ci --vm-service-uri <uri> [options]
//   dart run fanny:fanny_ci --vm-service-uri-file <path> [options]
//
// Exit codes: 0 all passed, 1 run failed, 2 usage error.
import 'dart:convert';
import 'dart:io';

import '../tool/fanny_service_client.dart';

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
  });

  final String status;
  final List<String> failures;
  final int seconds;
  final int flaky;

  bool get ok => status == 'completed' && failures.isEmpty;
}

/// Parsed CLI flags for [runFannyCi].
class FannyCiOptions {
  FannyCiOptions({
    required this.vmServiceUri,
    this.only = const {},
    this.tags = const {},
    this.shard,
    this.timeout = const Duration(seconds: 180),
    this.reportDir,
    this.junit = false,
    this.cucumber = false,
    this.failOnFlaky = false,
    this.seed,
  });

  final String vmServiceUri;
  final Set<String> only;
  final Set<String> tags;
  final (int, int)? shard;
  final Duration timeout;
  final String? reportDir;
  final bool junit;
  final bool cucumber;
  final bool failOnFlaky;
  final int? seed;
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
  --shard <i/n>                 run 1-based shard i of n (round-robin)
  --timeout <seconds>           per-flow budget (default: 180)
  --report-dir <path>           write JSON (and optional JUnit/Cucumber) here
  --junit                       write consolidated junit.xml under --report-dir
  --cucumber                    write cucumber.ndjson under --report-dir,
                                and extract before/after PNGs and requests.sh
  --fail-on-flaky               exit 1 when any step passed only after retry
  --seed <int>                  reuse this seed for every flow's \$random.* values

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
  return _gate(parsed as FannyCiOptions);
}

/// Returns [FannyCiOptions] or an error message.
Object parseFannyCiArgs(List<String> args) {
  final positional = args.where((a) => !a.startsWith('--')).toList();
  final only = _csvOption(args, 'only');
  final tags = _csvOption(args, 'tag');
  final shardRaw = _option(args, 'shard');
  (int, int)? shard;
  if (shardRaw != null && shardRaw.trim().isNotEmpty) {
    shard = _parseShard(shardRaw);
    if (shard == null) {
      return '--shard must be "i/n" with 1 <= i <= n, got "$shardRaw".';
    }
  }
  final reportDir = _option(args, 'report-dir');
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
    'shard',
    'timeout',
    'report-dir',
    'junit',
    'cucumber',
    'fail-on-flaky',
    'seed',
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

  return FannyCiOptions(
    vmServiceUri: uri,
    only: only,
    tags: tags,
    shard: shard,
    timeout: Duration(seconds: timeoutSecs),
    reportDir: reportDir,
    junit: args.contains('--junit'),
    cucumber: args.contains('--cucumber'),
    failOnFlaky: args.contains('--fail-on-flaky'),
    seed: seed,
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
            if (flow.hasAllTags(options.tags)) flow,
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
        '${options.tags.isEmpty ? '' : ', none matching --tag'}',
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
    var flakyCount = 0;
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
      flakyCount += outcome.flaky;
      stdout.writeln(
        '${outcome.ok ? 'ok  ' : 'FAIL'} ${flow.id} '
        '(${flow.steps} steps, ${outcome.seconds}s)'
        '${outcome.ok ? '' : ' — ${outcome.status}'}'
        '${outcome.flaky > 0 ? ' · ${outcome.flaky} flaky' : ''}',
      );
      for (final failure in outcome.failures) {
        stdout.writeln('       $failure');
      }
      if (!outcome.ok) broken[flow.id] = outcome;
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

    stdout.writeln(
      '\n${runnable.length - broken.length}/${runnable.length} passed'
      '${broken.isEmpty ? '' : ', failed: ${broken.keys.join(', ')}'}'
      '${flakyCount > 0 ? ', flaky steps: $flakyCount' : ''}',
    );

    if (broken.isNotEmpty) return 1;
    if (options.failOnFlaky && flakyCount > 0) {
      stderr.writeln(
        '--fail-on-flaky: $flakyCount step(s) passed only after retry.',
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
  var flaky = 0;
  for (final raw in (run['steps'] as List? ?? const [])) {
    final step = (raw as Map).cast<String, Object?>();
    final outcome = '${step['outcome'] ?? step['status']}';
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

Set<String> _csvOption(List<String> args, String name) {
  final raw = _option(args, name) ?? '';
  return {
    for (final part in raw.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  };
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
            'shard',
            'timeout',
            'report-dir',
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
