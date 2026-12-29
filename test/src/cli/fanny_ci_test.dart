@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../bin/fanny_ci.dart';

void main() {
  group('parseFannyCiArgs', () {
    test('accepts --vm-service-uri and --only', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri',
        'http://127.0.0.1:1/',
        '--only=smoke,login',
        '--timeout=90',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      final options = parsed as FannyCiOptions;
      expect(options.vmServiceUri, 'http://127.0.0.1:1/');
      expect(options.only, {'smoke', 'login'});
      expect(options.timeout, const Duration(seconds: 90));
    });

    test('reads --vm-service-uri-file', () {
      final file = File(
        '${Directory.systemTemp.createTempSync('fanny_ci_uri_').path}/uri.txt',
      )..writeAsStringSync('http://127.0.0.1:9999/auth=/');
      addTearDown(() {
        final parent = file.parent;
        if (parent.existsSync()) parent.deleteSync(recursive: true);
      });

      final parsed = parseFannyCiArgs([
        '--vm-service-uri-file=${file.path}',
        '--report-dir=/tmp/reports',
        '--junit',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      final options = parsed as FannyCiOptions;
      expect(options.vmServiceUri, 'http://127.0.0.1:9999/auth=/');
      expect(options.junit, isTrue);
      expect(options.reportDir, '/tmp/reports');
    });

    test('rejects missing URI', () {
      expect(parseFannyCiArgs(const []), isA<String>());
    });

    test('rejects --junit without --report-dir', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--junit',
      ]);
      expect(parsed, contains('--junit needs --report-dir'));
    });

    test('accepts a positional URI for the device_gate shim', () {
      final parsed = parseFannyCiArgs(['http://127.0.0.1:55/']);
      expect(parsed, isA<FannyCiOptions>());
      expect((parsed as FannyCiOptions).vmServiceUri, 'http://127.0.0.1:55/');
    });

    test('accepts --fail-on-flaky', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--fail-on-flaky',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      expect((parsed as FannyCiOptions).failOnFlaky, isTrue);
    });

    test('accepts --quarantine', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--quarantine=flaky_sync,slow_job',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      expect((parsed as FannyCiOptions).quarantine, {'flaky_sync', 'slow_job'});
    });

    test('accepts repair flags with --report-dir', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--report-dir=/tmp/reports',
        '--repair-patch=/tmp/reports/custom.patch',
        '--apply-repairs',
        '--fail-on-repair',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      final options = parsed as FannyCiOptions;
      expect(options.repairPatch, '/tmp/reports/custom.patch');
      expect(options.applyRepairs, isTrue);
      expect(options.failOnRepair, isTrue);
    });

    test('rejects --fail-on-repair without --report-dir', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--fail-on-repair',
      ]);
      expect(parsed, contains('--fail-on-repair needs --report-dir'));
    });

    test('accepts --tag', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--tag=smoke,p0',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      expect((parsed as FannyCiOptions).tags, {'smoke', 'p0'});
    });

    test('accepts and validates --shard', () {
      final parsed = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--shard=2/4',
      ]);
      expect(parsed, isA<FannyCiOptions>());
      expect((parsed as FannyCiOptions).shard, (2, 4));

      final bad = parseFannyCiArgs([
        '--vm-service-uri=http://127.0.0.1:1/',
        '--shard=5/4',
      ]);
      expect(bad, isA<String>());
      expect(bad, contains('--shard'));
    });
  });

  group('mergeJunitDocuments', () {
    test('merges per-flow suites and totals attributes', () {
      const a =
          '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<testsuites tests="2" failures="1" errors="0" skipped="0" '
          'time="0.500">\n'
          '  <testsuite name="A" tests="2" failures="1" errors="0" '
          'skipped="0" time="0.500">\n'
          '    <testcase classname="a" name="s1" time="0.500"/>\n'
          '  </testsuite>\n'
          '</testsuites>\n';
      const b =
          '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<testsuites tests="3" failures="0" errors="1" skipped="1" '
          'time="1.250">\n'
          '  <testsuite name="B" tests="3" failures="0" errors="1" '
          'skipped="1" time="1.250">\n'
          '    <testcase classname="b" name="s2" time="1.250"/>\n'
          '  </testsuite>\n'
          '</testsuites>\n';
      final merged = mergeJunitDocuments(const [a, b]);
      expect(
        merged,
        contains(
          '<testsuites tests="5" failures="1" errors="1" skipped="1" '
          'time="1.750">',
        ),
      );
      expect(merged, contains('<testsuite name="A"'));
      expect(merged, contains('<testsuite name="B"'));
    });
  });

  group('readJsonReport', () {
    test('collects failures and flaky counts', () {
      final body = jsonEncode({
        'status': 'completed',
        'steps': [
          {'index': 1, 'id': 'a', 'action': 'ui.tap', 'outcome': 'success'},
          {
            'index': 2,
            'id': 'b',
            'action': 'ui.tap',
            'outcome': 'flaky',
            'error': 'first miss',
          },
          {
            'index': 3,
            'id': 'c',
            'action': 'ui.waitFor',
            'outcome': 'failed',
            'error': 'gone',
          },
        ],
      });
      final outcome = readJsonReport(body, seconds: 4);
      expect(outcome.ok, isFalse);
      expect(outcome.flaky, 1);
      expect(outcome.failures, hasLength(1));
      expect(outcome.failures.single, contains('gone'));
    });
  });

  group('writeCucumberEvidence', () {
    test('writes before/after PNGs and requests.sh', () {
      final dir = Directory.systemTemp.createTempSync('fanny_ci_evidence_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final png = base64Encode([137, 80, 78, 71, 1, 2, 3]);
      final ndjson = [
        jsonEncode({
          'attachment': {
            'body': png,
            'contentEncoding': 'BASE64',
            'fileName': 'pay-before.png',
            'mediaType': 'image/png',
          },
        }),
        jsonEncode({
          'attachment': {
            'body': png,
            'contentEncoding': 'BASE64',
            'fileName': 'pay-after.png',
            'mediaType': 'image/png',
          },
        }),
        jsonEncode({
          'attachment': {
            'body': 'curl https://example.test',
            'contentEncoding': 'IDENTITY',
            'fileName': 'pay-requests.sh',
            'mediaType': 'text/plain',
          },
        }),
        jsonEncode({
          'attachment': {
            'body': png,
            'contentEncoding': 'BASE64',
            'fileName': 'pay-filmstrip.png',
            'mediaType': 'image/png',
          },
        }),
      ].join('\n');

      final written = writeCucumberEvidence(ndjson, dir);
      expect(written, hasLength(3));
      expect(File('${dir.path}/evidence/pay-before.png').existsSync(), isTrue);
      expect(File('${dir.path}/evidence/pay-after.png').existsSync(), isTrue);
      expect(
        File('${dir.path}/evidence/pay-requests.sh').readAsStringSync(),
        'curl https://example.test',
      );
      expect(
        File('${dir.path}/evidence/pay-filmstrip.png').existsSync(),
        isFalse,
      );
    });
  });

  group('help', () {
    test('exits 0', () async {
      expect(await runFannyCi(const ['--help']), 0);
    });
  });
}
