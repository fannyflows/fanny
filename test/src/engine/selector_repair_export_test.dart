@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/selector_repair_ci.dart';

void main() {
  group('SelectorRepairExport', () {
    test('collects failed-step repairs and skips successes', () {
      final reports = [
        {
          'flow': {'id': 'checkout', 'name': 'Checkout'},
          'status': 'error',
          'steps': [
            {
              'index': 1,
              'id': 'open',
              'action': 'ui.tap',
              'outcome': 'success',
              'selectorRepair': {
                'finder': 'key',
                'previousValue': 'ignored',
                'replacement': 'nope',
              },
            },
            {
              'index': 2,
              'id': 'pay',
              'action': 'ui.tap',
              'outcome': 'failed',
              'selectorRepair': {
                'finder': 'key',
                'previousValue': 'payBtn',
                'replacement': 'submitPay',
                'target': 'assets/dev_flows/checkout.json',
              },
            },
          ],
        },
      ];

      final repairs = SelectorRepairExport.collectFromReports(reports);
      expect(repairs, hasLength(1));
      expect(repairs.single.flowId, 'checkout');
      expect(repairs.single.stepId, 'pay');
      expect(repairs.single.previousValue, 'payBtn');
      expect(repairs.single.replacement, 'submitPay');
      expect(repairs.single.flowFile, 'assets/dev_flows/checkout.json');
    });

    test('rewrites only the matching finder and keeps other lines', () {
      const source = '''
{
  "flows": [
    {
      "id": "checkout",
      "name": "Checkout",
      "steps": [
        {
          "id": "pay",
          "name": "Pay",
          "action": "ui.tap",
          "params": {
            "key": "payBtn",
            "timeoutSeconds": 2
          }
        },
        {
          "id": "done",
          "name": "Done",
          "action": "ui.waitFor",
          "params": {
            "key": "doneBtn"
          }
        }
      ]
    }
  ]
}
''';
      const repair = SelectorRepairRecord(
        flowId: 'checkout',
        flowFile: 'assets/dev_flows/checkout.json',
        stepId: 'pay',
        stepIndex: 2,
        action: 'ui.tap',
        finder: 'key',
        previousValue: 'payBtn',
        replacement: 'submitPay',
      );

      final next = SelectorRepairExport.applyToFlowSource(source, [repair]);
      expect(next, contains('"key": "submitPay"'));
      expect(next, contains('"key": "doneBtn"'));
      expect(next, contains('"timeoutSeconds": 2'));
      expect(next, isNot(contains('"key": "payBtn"')));

      final patch = SelectorRepairExport.unifiedPatch(
        before: {'assets/dev_flows/checkout.json': source},
        after: {'assets/dev_flows/checkout.json': next},
      );
      expect(patch, contains('--- a/assets/dev_flows/checkout.json'));
      expect(patch, contains('+++ b/assets/dev_flows/checkout.json'));
      expect(patch, contains('-            "key": "payBtn",'));
      expect(patch, contains('+            "key": "submitPay",'));
      expect(patch, isNot(contains('doneBtn')));
    });

    test('git apply accepts the unified patch and yields valid JSON', () {
      final dir = Directory.systemTemp.createTempSync('fanny_repair_git_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final flowPath = '${dir.path}/checkout.json';
      const source = '''
{
  "flows": [
    {
      "id": "checkout",
      "name": "Checkout",
      "steps": [
        {
          "id": "pay",
          "name": "Pay",
          "action": "ui.tap",
          "params": {
            "key": "payBtn"
          }
        }
      ]
    }
  ]
}
''';
      File(flowPath).writeAsStringSync(source);
      const repair = SelectorRepairRecord(
        flowId: 'checkout',
        flowFile: 'checkout.json',
        stepId: 'pay',
        stepIndex: 1,
        action: 'ui.tap',
        finder: 'key',
        previousValue: 'payBtn',
        replacement: 'submitPay',
      );
      final next = SelectorRepairExport.applyToFlowSource(source, [repair]);
      final patch = SelectorRepairExport.unifiedPatch(
        before: {'checkout.json': source},
        after: {'checkout.json': next},
      );
      final patchFile = File('${dir.path}/selector-repairs.patch')
        ..writeAsStringSync(patch);

      final applied = Process.runSync('git', [
        'apply',
        patchFile.path,
      ], workingDirectory: dir.path);
      expect(applied.exitCode, 0, reason: '${applied.stderr}');

      final decoded = jsonDecode(File(flowPath).readAsStringSync());
      expect(decoded, isA<Map>());
      final flows = (decoded as Map)['flows'] as List;
      final step = ((flows.first as Map)['steps'] as List).first as Map;
      expect((step['params'] as Map)['key'], 'submitPay');
    });
  });

  group('exportSelectorRepairs', () {
    test('writes JSON and patch, and --apply updates the flow file', () {
      final root = Directory.systemTemp.createTempSync('fanny_repair_ci_');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final flowsDir = Directory('${root.path}/assets/dev_flows')
        ..createSync(recursive: true);
      final flowFile = File('${flowsDir.path}/checkout.json')
        ..writeAsStringSync('''
{
  "flows": [
    {
      "id": "checkout",
      "name": "Checkout",
      "steps": [
        {
          "id": "pay",
          "name": "Pay",
          "action": "ui.tap",
          "params": {
            "key": "payBtn"
          }
        }
      ]
    }
  ]
}
''');
      final reportDir = Directory('${root.path}/reports')..createSync();
      File('${reportDir.path}/checkout.json').writeAsStringSync(
        jsonEncode({
          'flow': {'id': 'checkout', 'name': 'Checkout'},
          'status': 'error',
          'steps': [
            {
              'index': 1,
              'id': 'pay',
              'action': 'ui.tap',
              'outcome': 'failed',
              'selectorRepair': {
                'finder': 'key',
                'previousValue': 'payBtn',
                'replacement': 'submitPay',
                'target': flowFile.path,
              },
            },
          ],
        }),
      );

      final dry = exportSelectorRepairs(
        reportDir: reportDir.path,
        flowsDir: flowsDir.path,
      );
      expect(dry.count, 1);
      expect(
        File('${reportDir.path}/selector-repairs.json').existsSync(),
        isTrue,
      );
      expect(
        File('${reportDir.path}/selector-repairs.patch').existsSync(),
        isTrue,
      );
      expect(flowFile.readAsStringSync(), contains('"key": "payBtn"'));

      final applied = exportSelectorRepairs(
        reportDir: reportDir.path,
        flowsDir: flowsDir.path,
        apply: true,
      );
      expect(applied.applied, isTrue);
      expect(flowFile.readAsStringSync(), contains('"key": "submitPay"'));
      expect(flowFile.readAsStringSync(), isNot(contains('"key": "payBtn"')));
    });
  });
}
