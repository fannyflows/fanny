// Checks Fanny flow catalogs without running the app.
//
//   dart run fanny:fanny_lint [dir ...] [--app-actions app.a,app.b] [--json]
//
// Imports only Flutter-free parts of the package, so this runs under the
// plain Dart VM inside any Flutter app.
import 'dart:convert';
import 'dart:io';

import 'package:fanny/src/engine/fanny_flow_folders.dart';
import 'package:fanny/src/engine/flow_catalog_lint.dart';

import '../tool/fanny_run_plans.dart';

Future<int> _run(List<String> args) async {
  if (args.contains('-h') || args.contains('--help')) {
    stdout.writeln(
      'Usage: dart run fanny:fanny_lint [dir ...] [--served dir] '
      '[--app-actions a,b] [--tag a,b] [--exclude-tag a,b] [--plan name] [--json] [--print-dirs]'
      '\n\n'
      '  dir           catalog directory (repeatable). When omitted, uses\n'
      '                pubspec.yaml `fanny: flows:` or $kDefaultFlowFolder.\n'
      '  --served      a directory of catalogs you host instead of bundle,\n'
      '                comma-separated or repeated. Linted together with\n'
      '                dir, so a served flow may ui.runFlow a bundled one,\n'
      '                and not expected under flutter: assets:.\n'
      '  --app-actions comma-separated app.* handlers the host registers.\n'
      '                Given, any other app.* is reported; omitted, every\n'
      '                app.* is accepted.\n'
      '  --tag         only report issues on flows that carry every listed\n'
      '                tag (catalog-level issues still report).\n'
      '  --exclude-tag skip flows that carry any listed tag.\n'
      '  --plan        use tags, excludeTags and only from a named plan\n'
      '                in fanny.plans.json (or --plans <path>).\n'
      '  --print-dirs  print resolved catalog folders (one per line) and exit.\n'
      '  --json        one JSON object on stdout, for a tool rather than a\n'
      '                person. Every outcome is JSON, failures included.',
    );
    return 0;
  }

  final asJson = args.contains('--json');
  final printDirs = args.contains('--print-dirs');
  final appActions = <String>{};
  final tags = <String>{};
  final excludeTags = <String>{};
  String? planName;
  var plansPath = 'fanny.plans.json';
  final positionalDirs = <String>[];
  // Catalogs the app fetches rather than ships. They belong in the same lint
  // run as the bundled ones — one catalog is what the runner ends up with —
  // but not in the pubspec check, which they will never satisfy.
  final servedPaths = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--json' || arg == '--print-dirs') {
      continue;
    } else if (arg == '--served') {
      if (i + 1 >= args.length) {
        stderr.writeln('--served needs a directory.');
        return 2;
      }
      servedPaths.addAll(
        args[++i].split(',').map((a) => a.trim()).where((a) => a.isNotEmpty),
      );
    } else if (arg.startsWith('--served=')) {
      servedPaths.addAll(
        arg
            .substring('--served='.length)
            .split(',')
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty),
      );
    } else if (arg == '--app-actions') {
      if (i + 1 >= args.length) {
        stderr.writeln('--app-actions needs a value.');
        return 2;
      }
      appActions.addAll(
        args[++i].split(',').map((a) => a.trim()).where((a) => a.isNotEmpty),
      );
    } else if (arg.startsWith('--app-actions=')) {
      appActions.addAll(
        arg
            .substring('--app-actions='.length)
            .split(',')
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty),
      );
    } else if (arg == '--tag') {
      if (i + 1 >= args.length) {
        stderr.writeln('--tag needs a value.');
        return 2;
      }
      tags.addAll(
        args[++i].split(',').map((a) => a.trim()).where((a) => a.isNotEmpty),
      );
    } else if (arg.startsWith('--tag=')) {
      tags.addAll(
        arg
            .substring('--tag='.length)
            .split(',')
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty),
      );
    } else if (arg == '--exclude-tag') {
      if (i + 1 >= args.length) {
        stderr.writeln('--exclude-tag needs a value.');
        return 2;
      }
      excludeTags.addAll(csvParts(args[++i]));
    } else if (arg.startsWith('--exclude-tag=')) {
      excludeTags.addAll(csvParts(arg.substring('--exclude-tag='.length)));
    } else if (arg == '--plan') {
      if (i + 1 >= args.length) {
        stderr.writeln('--plan needs a name.');
        return 2;
      }
      planName = args[++i].trim();
    } else if (arg.startsWith('--plan=')) {
      planName = arg.substring('--plan='.length).trim();
    } else if (arg == '--plans') {
      if (i + 1 >= args.length) {
        stderr.writeln('--plans needs a path.');
        return 2;
      }
      plansPath = args[++i];
    } else if (arg.startsWith('--plans=')) {
      plansPath = arg.substring('--plans='.length);
    } else if (arg.startsWith('-')) {
      stderr.writeln('Unknown option: $arg');
      return 2;
    } else {
      positionalDirs.add(arg);
    }
  }

  final pubspec = File('pubspec.yaml');
  final pubspecYaml = pubspec.existsSync() ? pubspec.readAsStringSync() : null;
  final dirPaths = resolveFlowFolders(
    explicit: positionalDirs.isEmpty ? null : positionalDirs,
    pubspecYaml: pubspecYaml,
  );

  if (printDirs) {
    for (final dir in dirPaths) {
      stdout.writeln(dir);
    }
    return 0;
  }

  final files = <File>[];
  for (final dirPath in dirPaths) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      return _bail(
        'No catalog directory at "$dirPath". Pass one as the first argument, '
        'or set fanny: flows: in pubspec.yaml.',
        asJson: asJson,
      );
    }
    final found = _catalogFiles(dir);
    if (found.isEmpty) {
      return _bail('No .json catalog in "$dirPath".', asJson: asJson);
    }
    files.addAll(found);
  }

  for (final path in servedPaths) {
    final served = Directory(path);
    if (!served.existsSync()) {
      return _bail('No served catalog directory at "$path".', asJson: asJson);
    }
    final servedFiles = _catalogFiles(served);
    if (servedFiles.isEmpty) {
      return _bail('No .json catalog in "$path".', asJson: asJson);
    }
    files.addAll(servedFiles);
  }

  // A file that will not decode is reported as an issue like any other, so
  // --json hands back one list a caller can walk instead of two channels.
  final catalogs = <String, Object?>{};
  final issues = <FlowLintIssue>[];
  for (final file in files) {
    try {
      catalogs[file.path] = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      issues.add(
        FlowLintIssue(
          rule: 'invalid-json',
          severity: FlowLintSeverity.error,
          message: 'invalid JSON: ${e.message}',
          path: file.path,
        ),
      );
    }
  }

  issues.addAll(FlowCatalogLint.run(catalogs, hostActions: appActions));
  for (final dirPath in dirPaths) {
    for (final warning in _pubspecAssetWarnings(dirPath)) {
      issues.add(
        FlowLintIssue(
          rule: 'assets-not-declared',
          severity: FlowLintSeverity.warning,
          message: warning,
          path: 'pubspec.yaml',
        ),
      );
    }
  }

  var only = <String>{};
  if (planName != null) {
    final resolved = resolveFlowPlan(plansPath, planName);
    if (resolved is String) {
      return _bail(resolved, asJson: asJson);
    }
    final plan = resolved as FlowPlan;
    if (tags.isEmpty) tags.addAll(plan.tags);
    if (excludeTags.isEmpty) excludeTags.addAll(plan.excludeTags);
    only = plan.only;
  }
  final matchingFlowIds = tags.isEmpty && excludeTags.isEmpty && only.isEmpty
      ? null
      : _flowIdsWithTags(catalogs, tags, excludeTags, only);
  final filtered = matchingFlowIds == null
      ? issues
      : [
          for (final issue in issues)
            if (issue.flowId == null || matchingFlowIds.contains(issue.flowId))
              issue,
        ];

  final errors = filtered.where((i) => i.isError).length;
  final warnings = filtered.length - errors;

  if (asJson) {
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'ok': errors == 0,
        'checked': files.length,
        'dirs': dirPaths,
        'errors': errors,
        'warnings': warnings,
        if (tags.isNotEmpty) 'tag': tags.toList()..sort(),
        'issues': [for (final issue in filtered) issue.toJson()],
      }),
    );
    return errors > 0 ? 1 : 0;
  }

  for (final issue in filtered) {
    stdout.writeln('${issue.isError ? 'error ' : 'warn  '} ${issue.format()}');
  }
  stdout.writeln(
    '\n${files.length} catalog(s) checked: $errors error(s), '
    '$warnings warning(s)'
    '${tags.isEmpty ? '' : ' (tag=${tags.join(',')})'}.',
  );
  return errors > 0 ? 1 : 0;
}

/// Flow ids that carry every entry in [requiredTags].
Set<String> _flowIdsWithTags(
  Map<String, Object?> catalogs,
  Set<String> requiredTags,
  Set<String> excludeTags,
  Set<String> only,
) {
  final ids = <String>{};
  for (final raw in catalogs.values) {
    if (raw is! Map) continue;
    final flows = raw['flows'];
    if (flows is! List) continue;
    for (final entry in flows) {
      if (entry is! Map) continue;
      final id = entry['id'];
      if (id is! String || id.isEmpty) continue;
      if (only.isNotEmpty && !only.contains(id)) continue;
      final tags = entry['tags'];
      final have = <String>{
        if (tags is List)
          for (final tag in tags)
            if (tag is String && tag.trim().isNotEmpty) tag.trim(),
      };
      if (flowMatchesTags(have, require: requiredTags, exclude: excludeTags)) {
        ids.add(id);
      }
    }
  }
  return ids;
}

/// Reports a failure that stopped the lint before it ran, on the channel the
/// caller asked for.
int _bail(String message, {required bool asJson}) {
  if (asJson) {
    stdout.writeln(jsonEncode({'ok': false, 'error': message}));
  } else {
    stderr.writeln(message);
  }
  return 2;
}

List<File> _catalogFiles(Directory dir) {
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// Best-effort check that [dirPath] is declared under `flutter: assets:`.
///
/// Line-based rather than a real YAML parse, to keep the package
/// dependency-free. Returns nothing when there is no pubspec to read.
/// Package asset paths (`packages/…`) are skipped — they ship with the
/// dependency, not the host pubspec.
List<String> _pubspecAssetWarnings(String dirPath) {
  if (dirPath.startsWith('packages/')) return const [];
  final pubspec = File('pubspec.yaml');
  if (!pubspec.existsSync()) return const [];

  final wanted = dirPath.endsWith('/') ? dirPath : '$dirPath/';
  var inAssets = false;
  for (final raw in pubspec.readAsLinesSync()) {
    final line = raw.trim();
    if (line.startsWith('#')) continue;
    if (line == 'assets:') {
      inAssets = true;
      continue;
    }
    if (inAssets) {
      if (!line.startsWith('-')) {
        if (line.isNotEmpty) inAssets = false;
        continue;
      }
      final entry = line
          .substring(1)
          .trim()
          .replaceAll(RegExp(r'^["\x27]|["\x27]$'), '');
      final normalised = entry.endsWith('/') ? entry : '$entry/';
      if (wanted == normalised || wanted.startsWith(normalised)) {
        return const [];
      }
    }
  }
  return [
    'pubspec.yaml does not list "$wanted" under flutter: assets:, so the '
        'runner will not find these catalogs in a build.',
  ];
}

Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}
