@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../ci-action/report.dart';

void main() {
  group('indexFlowSources', () {
    test('maps flow ids and step ids to file and line numbers', () {
      final root = Directory.systemTemp.createTempSync('fanny_ci_action_src_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });

      final flowsDir = Directory('${root.path}/example/assets/dev_flows')
        ..createSync(recursive: true);
      final file = File('${flowsDir.path}/smoke.json')
        ..writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'flows': [
              {
                'id': 'smoke',
                'name': 'Smoke',
                'steps': [
                  {
                    'id': 'tap_go',
                    'action': 'ui.tap',
                    'params': {'key': 'go'},
                  },
                  {
                    'id': 'check',
                    'action': 'ui.waitFor',
                    'params': {'key': 'ok'},
                  },
                ],
              },
            ],
          }),
        );

      final index = indexFlowSources(flowsDir, repoRoot: root.path);
      final stepLoc = index.locate('smoke', 'check');
      expect(stepLoc, isNotNull);
      expect(stepLoc!.file, 'example/assets/dev_flows/smoke.json');
      expect(stepLoc.line, isNotNull);

      final lines = file.readAsLinesSync();
      expect(lines[stepLoc.line! - 1], contains('"id": "check"'));

      final flowLoc = index.locate('smoke', 'unknown_step');
      expect(flowLoc, isNotNull);
      expect(lines[flowLoc!.line! - 1], contains('"id": "smoke"'));
    });
  });

  group('loadFlowReports & buildStepSummary & buildAnnotations', () {
    test('reads per-flow JSON reports, renders summary and PR annotations', () {
      final dir = Directory.systemTemp.createTempSync('fanny_ci_action_rep_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      File('${dir.path}/smoke.json').writeAsStringSync(
        jsonEncode({
          'flow': {'id': 'smoke', 'name': 'Smoke'},
          'status': 'completed',
          'steps': [
            {
              'index': 1,
              'id': 'tap_go',
              'name': 'Tap go',
              'action': 'ui.tap',
              'outcome': 'flaky',
              'durationMs': 420,
              'error': 'first attempt missed',
            },
          ],
        }),
      );

      File('${dir.path}/checkout.json').writeAsStringSync(
        jsonEncode({
          'flow': {'id': 'checkout', 'name': 'Checkout'},
          'status': 'error',
          'steps': [
            {
              'index': 1,
              'id': 'open',
              'name': 'Open',
              'action': 'ui.tap',
              'outcome': 'success',
              'durationMs': 100,
            },
            {
              'index': 2,
              'id': 'pay',
              'name': 'Pay',
              'action': 'ui.tap',
              'outcome': 'failed',
              'durationMs': 1500,
              'error': 'key=payBtn missing, retry:\nline 2',
              'selectorRepair': {
                'finder': 'key',
                'previousValue': 'payBtn',
                'replacement': 'submitPay',
              },
            },
          ],
        }),
      );

      File('${dir.path}/flaky_q.json').writeAsStringSync(
        jsonEncode({
          'flow': {'id': 'flaky_q', 'name': 'Quarantined'},
          'status': 'error',
          'steps': [
            {
              'index': 1,
              'id': 'q1',
              'name': 'Q1',
              'action': 'ui.waitFor',
              'outcome': 'failed',
              'durationMs': 200,
              'error': 'timed out',
            },
          ],
        }),
      );

      final flows = loadFlowReports(dir, quarantined: const {'flaky_q'});
      expect(flows.map((f) => f.flowId), ['checkout', 'flaky_q', 'smoke']);

      final summary = buildStepSummary(
        flows,
        mode: 'gate',
        tags: 'smoke,p0',
        shard: '1/2',
        artifactName: 'fanny-reports',
        hasHtml: true,
        hasJunit: true,
      );
      expect(summary, contains('## Fanny CI (`gate`)'));
      expect(summary, contains('tags: `smoke,p0`'));
      expect(summary, contains('shard: `1/2`'));
      expect(summary, contains('**Passed:** 1/3'));
      expect(summary, contains('**Failed:** 1'));
      expect(summary, contains('**Quarantined:** 1'));
      expect(summary, contains('**Flaky steps:** 1'));
      expect(summary, contains('| `checkout` | FAIL |'));
      expect(summary, contains('| `flaky_q` | QUARANTINED |'));
      expect(summary, contains('| `smoke` | PASS |'));
      expect(
        summary,
        contains('selector suggestion: key "payBtn" -> "submitPay"'),
      );
      expect(summary, contains('`cucumber.html`'));
      expect(summary, contains('`junit.xml`'));

      final sources = FlowSourceIndex(
        flows: const {
          'checkout': SourceLocation(
            file: 'assets/dev_flows/checkout.json',
            line: 3,
          ),
        },
        steps: const {
          'checkout::pay': SourceLocation(
            file: 'assets/dev_flows/checkout.json',
            line: 14,
          ),
        },
      );
      final annotations = buildAnnotations(flows, sources: sources);
      expect(annotations, hasLength(3));
      expect(
        annotations[0],
        startsWith(
          '::error file=assets/dev_flows/checkout.json,line=14,'
          'title=Fanny%3A checkout step 2 (ui.tap)::',
        ),
      );
      expect(annotations[0], contains('%0Aline 2'));
      expect(annotations[0], contains('submitPay'));
      expect(
        annotations[1],
        startsWith('::warning title=Fanny (quarantined)%3A flaky_q'),
      );
      expect(
        annotations[2],
        startsWith('::warning title=Fanny (flaky)%3A smoke'),
      );
    });

    test('summarizes selector repairs and emits notice annotations', () {
      final repairs = [
        const SelectorRepairSummary(
          flowId: 'checkout',
          flowFile: 'assets/dev_flows/checkout.json',
          stepId: 'pay',
          stepIndex: 2,
          finder: 'key',
          previousValue: 'payBtn',
          replacement: 'submitPay',
          line: 14,
        ),
      ];
      final summary = buildStepSummary(
        const [],
        repairs: repairs,
        hasRepairPatch: true,
      );
      expect(summary, contains('### Selector repairs'));
      expect(
        summary,
        contains('| Flow file | Step | Old selector | New selector |'),
      );
      expect(summary, contains('`assets/dev_flows/checkout.json`'));
      expect(summary, contains('`payBtn`'));
      expect(summary, contains('`submitPay`'));
      expect(summary, contains('git apply selector-repairs.patch'));
      expect(summary, contains('`selector-repairs.json`'));

      final annotations = buildAnnotations(const [], repairs: repairs);
      expect(annotations, hasLength(1));
      expect(
        annotations.single,
        startsWith(
          '::notice file=assets/dev_flows/checkout.json,line=14,'
          'title=Selector repaired::',
        ),
      );
      expect(annotations.single, contains('submitPay'));
    });

    test('falls back to batch.json when per-flow files are absent', () {
      final dir = Directory.systemTemp.createTempSync('fanny_ci_action_batch_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      File('${dir.path}/batch.json').writeAsStringSync(
        jsonEncode({
          'status': 'completed',
          'total': 1,
          'done': 1,
          'passed': 1,
          'failed': 0,
          'flows': [
            {
              'flowId': 'smoke',
              'name': 'Smoke',
              'status': 'completed',
              'steps': 3,
              'ran': 3,
              'summary': {
                'success': 3,
                'failed': 0,
                'blocked': 0,
                'skipped': 0,
                'flaky': 0,
              },
            },
          ],
        }),
      );

      final flows = loadFlowReports(dir);
      expect(flows, hasLength(1));
      expect(flows.single.flowId, 'smoke');
      expect(flows.single.ok, isTrue);
    });
  });

  group('cucumberNdjsonToHtml', () {
    test(
      'renders features, steps, errors, PNG screenshots and text attachments',
      () {
        final png = base64Encode([137, 80, 78, 71, 1, 2, 3]);
        final ndjson = [
          jsonEncode({
            'meta': {
              'implementation': {'name': 'Fanny', 'version': '1.7.0'},
              'runtime': {'name': 'Flutter'},
            },
          }),
          jsonEncode({
            'gherkinDocument': {
              'uri': 'fanny/pay.feature',
              'feature': {
                'name': 'Pay <order>',
                'description': 'Checks payment',
                'children': [
                  {
                    'scenario': {
                      'steps': [
                        {'id': 'a1', 'keyword': 'When ', 'text': 'Tap <pay>'},
                      ],
                    },
                  },
                ],
              },
            },
          }),
          jsonEncode({
            'pickle': {
              'id': 'p1',
              'uri': 'fanny/pay.feature',
              'name': 'Pay <order>',
              'steps': [
                {
                  'id': 'ps1',
                  'astNodeIds': ['a1'],
                  'text': 'Tap <pay>',
                },
              ],
            },
          }),
          jsonEncode({
            'testCase': {
              'id': 'tc1',
              'pickleId': 'p1',
              'testSteps': [
                {'id': 'ts1', 'pickleStepId': 'ps1'},
              ],
            },
          }),
          jsonEncode({
            'testCaseStarted': {'id': 'tcs1', 'testCaseId': 'tc1'},
          }),
          jsonEncode({
            'testStepFinished': {
              'testCaseStartedId': 'tcs1',
              'testStepId': 'ts1',
              'testStepResult': {
                'status': 'FAILED',
                'duration': {'seconds': 2, 'nanos': 500000000},
                'message': 'boom <script>',
              },
            },
          }),
          jsonEncode({
            'attachment': {
              'testCaseStartedId': 'tcs1',
              'testStepId': 'ts1',
              'fileName': 'pay-after.png',
              'mediaType': 'image/png',
              'contentEncoding': 'BASE64',
              'body': png,
            },
          }),
          jsonEncode({
            'attachment': {
              'testCaseStartedId': 'tcs1',
              'testStepId': 'ts1',
              'fileName': 'pay-requests.sh',
              'mediaType': 'text/plain',
              'contentEncoding': 'IDENTITY',
              'body': 'curl https://example.test/pay',
            },
          }),
        ].join('\n');

        final html = cucumberNdjsonToHtml(ndjson);
        expect(html, contains('<!DOCTYPE html>'));
        expect(html, contains('Pay &lt;order&gt;'));
        expect(html, contains('Tap &lt;pay&gt;'));
        expect(html, contains('boom &lt;script&gt;'));
        expect(html, isNot(contains('<script>')));
        expect(html, contains('data:image/png;base64,$png'));
        expect(html, contains('pay-requests.sh'));
        expect(html, contains('curl https://example.test/pay'));
        expect(html, contains('<details class="flow flow-fail" open>'));
      },
    );
  });

  group('runCiActionReport CLI', () {
    test('writes cucumber.html, summary file and github outputs', () {
      final dir = Directory.systemTemp.createTempSync('fanny_ci_action_e2e_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final reportDir = Directory('${dir.path}/reports')..createSync();
      File('${reportDir.path}/smoke.json').writeAsStringSync(
        jsonEncode({
          'flow': {'id': 'smoke', 'name': 'Smoke'},
          'status': 'completed',
          'steps': [
            {
              'index': 1,
              'id': 's1',
              'action': 'ui.tap',
              'outcome': 'success',
              'durationMs': 50,
            },
          ],
        }),
      );
      File('${reportDir.path}/junit.xml').writeAsStringSync('<testsuites/>');
      File('${reportDir.path}/cucumber.ndjson').writeAsStringSync(
        jsonEncode({
          'meta': {
            'implementation': {'name': 'Fanny', 'version': '1.7.0'},
          },
        }),
      );

      final summary = File('${dir.path}/summary.md');
      final output = File('${dir.path}/output.txt');

      final code = runCiActionReport([
        '--report-dir=${reportDir.path}',
        '--summary-file=${summary.path}',
        '--github-output=${output.path}',
        '--mode=device',
        '--artifact-name=dev-reports',
      ]);

      expect(code, 0);
      expect(File('${reportDir.path}/cucumber.html').existsSync(), isTrue);
      expect(summary.readAsStringSync(), contains('## Fanny CI (`device`)'));
      final outputs = output.readAsStringSync();
      expect(outputs, contains('passed=1'));
      expect(outputs, contains('failed=0'));
      expect(outputs, contains('flaky=0'));
      expect(outputs, contains('cucumber.html'));
      expect(outputs, contains('junit.xml'));
    });

    test('returns 0 quietly when report-dir does not exist', () {
      expect(runCiActionReport(['--report-dir=/nonexistent/fanny/reports']), 0);
    });
  });

  group('ci-action/action.yml', () {
    test(
      'declares composite action with required inputs and reporting steps',
      () {
        final file = File('ci-action/action.yml');
        expect(file.existsSync(), isTrue);
        final body = file.readAsStringSync();
        expect(body, contains('using: composite'));
        for (final input in [
          'mode:',
          'flows-dir:',
          'tags:',
          'exclude-tags:',
          'plan:',
          'history:',
          'shard:',
          'fail-on-flaky:',
          'working-directory:',
          'report-dir:',
          'artifact-name:',
        ]) {
          expect(body, contains(input));
        }
        expect(body, contains('report.dart'));
        expect(body, contains('GITHUB_STEP_SUMMARY'));
        expect(body, contains('actions/upload-artifact'));
      },
    );
  });
}
