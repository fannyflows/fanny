@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `dart run fanny:fanny_gate` writes a widget test into somebody else's
/// project, where nothing of ours runs again. A template nobody compiles is a
/// template that rots, so the example ships the generator's own output —
/// [_generated], byte for byte — and CI compiles it and runs it.
///
/// It is deliberately not named `*_test.dart`: `cd example && flutter test`
/// would then run the whole catalog twice. `flutter analyze` compiles it
/// either way, and a CI step runs it narrowed to a couple of flows.
const _generated = 'example/test/gate_template.dart';

/// The flags the committed copy was generated with.
const _flags = [
  '--stdout',
  '--import',
  'package:fanny_example/app/app.dart',
  '--import',
  'package:fanny_example/main.dart',
  '--app',
  'const FannyExampleApp()',
  '--wiring',
  'wireFanny()',
];

void main() {
  group('the gate the installer writes', () {
    late String generated;

    setUpAll(() {
      final result = Process.runSync('dart', [
        'run',
        'fanny:fanny_gate',
        ..._flags,
      ], workingDirectory: Directory.current.path);
      expect(
        result.exitCode,
        0,
        reason: 'the generator itself failed: ${result.stderr}',
      );
      generated = result.stdout as String;
    });

    test('is what the example ships, byte for byte', () {
      final committed = File(_generated);
      expect(committed.existsSync(), isTrue, reason: 'run from package root');

      expect(
        committed.readAsStringSync(),
        generated,
        reason:
            'bin/fanny_gate.dart and $_generated have drifted. Regenerate:\n'
            '  dart run fanny:fanny_gate --stdout ${_flags.skip(1).join(' ')} '
            '> $_generated\n'
            'That file is the only thing that compiles the template, so a '
            'change this test does not see is a change nobody compiles.',
      );
    });

    test('still handles every trap a widget test sets', () {
      // Each of these cost a wedged harness to find once. A template that
      // quietly loses one hands the next person the same afternoon.
      const required = {
        'UiFlowConfig.pace.value = UiFlowPace.fast':
            'Follow captures a PNG before every tap, which never completes '
            'under a fake clock',
        'UiFlowConfig.captureFailureScreenshots = false':
            'otherwise the failing step hangs instead of naming itself',
        'UiDriver.capturePngOverride':
            'ui.screenshot always captures and would hang under a fake clock',
        'FlowCatalogLoader.load()':
            'the catalog has to be read, and only outside testWidgets',
        'setUpAll': 'asset I/O never completes inside a test body',
        'Stopwatch': 'the budget is real seconds, not pumped ticks',
        'await tester.pump(tick)': 'the run waits for frames this loop makes',
        'FlowStepExpander.tryExpand':
            'ui.runFlow is inlined, so the file on disk mislabels the steps',
        'FANNY_GATE_ONLY': 'debugging one flow should not cost all of them',
        'FANNY_GATE_TAGS': 'CI can keep only flows that carry every listed tag',
        'FANNY_GATE_EXCLUDE_TAGS':
            'CI can skip flows that carry an excluded tag',
        'FANNY_GATE_PLAN': 'CI can run a named plan from the plans file',
        'FANNY_GATE_SHARD':
            'parallel CI jobs split the catalog deterministically',
        'FANNY_REPORT_DIR': 'CI jobs export JSON, JUnit and Cucumber directly',
        'FANNY_GATE_QUARANTINE':
            'quarantined flows run and report without failing the build',
        'FANNY_GATE_FAIL_ON_FLAKY':
            'strict CI runs can fail when a step only passes after retry',
        'FANNY_GATE_FAIL_ON_REPAIR':
            'strict CI runs can fail when a step suggested a selector repair',
        'selector-repairs.patch':
            'failed finders export a unified patch for git apply',
      };

      final missing = [
        for (final entry in required.entries)
          if (!generated.contains(entry.key)) '${entry.key} — ${entry.value}',
      ];

      expect(missing, isEmpty, reason: missing.join('\n'));
    });

    test('points at the page that explains itself', () {
      expect(
        generated,
        contains(
          'https://github.com/lovemydocs/fanny/blob/main/doc/ci-gate.md',
        ),
        reason:
            'the file lands in a project where our docs are not on disk, so '
            'an absolute link is the only one a reader can follow',
      );
    });
  });
}
