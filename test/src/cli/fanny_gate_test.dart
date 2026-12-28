@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fanny_gate CLI', () {
    test('--stdout includes sharding, report dir, quarantine and fail-on-flaky', () {
      final result = Process.runSync('dart', [
        'run',
        'fanny:fanny_gate',
        '--stdout',
        '--import',
        'package:my_app/main.dart',
        '--app',
        'const MyApp()',
        '--wiring',
        'wireFanny()',
      ], workingDirectory: Directory.current.path);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      final out = result.stdout as String;
      expect(out, contains("import 'package:my_app/main.dart';"));
      expect(out, contains('FANNY_GATE_SHARD'));
      expect(out, contains('FANNY_REPORT_DIR'));
      expect(out, contains('FANNY_GATE_QUARANTINE'));
      expect(out, contains('FANNY_GATE_FAIL_ON_FLAKY'));
      expect(out, contains('FANNY_GATE_FAIL_ON_REPAIR'));
      expect(out, contains('selector-repairs.patch'));
      expect(out, contains('FlowJunitReport.forBatch'));
      expect(out, contains('FlowCucumberReport.forBatch'));
      expect(out, contains('FlowBatchReport.forBatch'));
    });

    test('--install writes file and refuses overwrite without --force', () {
      final dir = Directory.systemTemp.createTempSync('fanny_gate_cli_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final target = '${dir.path}/flow_gate_test.dart';

      final first = Process.runSync('dart', [
        'run',
        'fanny:fanny_gate',
        '--install',
        '--out',
        target,
      ], workingDirectory: Directory.current.path);
      expect(first.exitCode, 0, reason: '${first.stderr}');
      expect(File(target).existsSync(), isTrue);

      final second = Process.runSync('dart', [
        'run',
        'fanny:fanny_gate',
        '--install',
        '--out',
        target,
      ], workingDirectory: Directory.current.path);
      expect(second.exitCode, 1);

      final forced = Process.runSync('dart', [
        'run',
        'fanny:fanny_gate',
        '--install',
        '--out',
        target,
        '--force',
      ], workingDirectory: Directory.current.path);
      expect(forced.exitCode, 0, reason: '${forced.stderr}');
    });
  });
}
