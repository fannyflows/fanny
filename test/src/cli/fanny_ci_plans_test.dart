@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../bin/fanny_ci.dart';
import '../../../tool/fanny_run_plans.dart';

void main() {
  test('flowMatchesTags requires every tag and drops excluded ones', () {
    expect(
      flowMatchesTags(['smoke', 'p0'], require: {'smoke'}, exclude: {}),
      isTrue,
    );
    expect(
      flowMatchesTags(['smoke'], require: {'smoke', 'p0'}, exclude: {}),
      isFalse,
    );
    expect(
      flowMatchesTags(['smoke', 'slow'], require: {'smoke'}, exclude: {'slow'}),
      isFalse,
    );
    expect(
      flowMatchesTags(['nightly'], require: {}, exclude: {'slow'}),
      isTrue,
    );
  });

  test('parseFannyCiArgs accepts exclude tags, plans, history, and watch', () {
    final parsed = parseFannyCiArgs([
      '--vm-service-uri=http://127.0.0.1:1/',
      '--exclude-tag=slow',
      '--exclude-tag',
      'wip,manual',
      '--plan=smoke',
      '--plans=ci/plans.json',
      '--history=build/history.jsonl',
      '--watch',
      '--flows-dir=flows',
    ]);
    expect(parsed, isA<FannyCiOptions>());
    final options = parsed as FannyCiOptions;
    expect(options.excludeTags, {'slow', 'wip', 'manual'});
    expect(options.plan, 'smoke');
    expect(options.plansPath, 'ci/plans.json');
    expect(options.historyPath, 'build/history.jsonl');
    expect(options.watch, isTrue);
    expect(options.flowsDir, 'flows');
  });

  test('a named plan supplies filters and explicit flags replace them', () {
    final dir = Directory.systemTemp.createTempSync('fanny_plans_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final plans = File('${dir.path}/fanny.plans.json')
      ..writeAsStringSync(
        jsonEncode({
          'plans': {
            'smoke': {
              'tags': ['smoke'],
              'excludeTags': ['slow'],
              'only': ['login'],
              'shard': '1/2',
            },
          },
        }),
      );

    final parsed = parseFannyCiArgs([
      '--vm-service-uri=http://127.0.0.1:1/',
      '--plan=smoke',
      '--plans=${plans.path}',
    ]);
    final applied = applyPlan(parsed as FannyCiOptions, [
      '--plan=smoke',
      '--plans=${plans.path}',
    ]);
    expect(applied, isA<FannyCiOptions>());
    final options = applied as FannyCiOptions;
    expect(options.tags, {'smoke'});
    expect(options.excludeTags, {'slow'});
    expect(options.only, {'login'});
    expect(options.shard, (1, 2));

    final overridden = applyPlan(
      parseFannyCiArgs([
            '--vm-service-uri=http://127.0.0.1:1/',
            '--plan=smoke',
            '--plans=${plans.path}',
            '--tag=p0',
          ])
          as FannyCiOptions,
      ['--plan=smoke', '--tag=p0'],
    );
    expect((overridden as FannyCiOptions).tags, {'p0'});
    expect(overridden.excludeTags, {'slow'});

    final missing = applyPlan(
      parseFannyCiArgs([
            '--vm-service-uri=http://127.0.0.1:1/',
            '--plan=nightly',
            '--plans=${plans.path}',
          ])
          as FannyCiOptions,
      ['--plan=nightly'],
    );
    expect(missing, isA<String>());
    expect(missing, contains('nightly'));
  });

  test('history flags steps that flip or pass only after retry', () {
    final dir = Directory.systemTemp.createTempSync('fanny_history_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final path = '${dir.path}/runs.jsonl';
    appendRunHistory(path, [
      const HistoryRun(
        flowId: 'login',
        status: 'completed',
        steps: [HistoryStep(id: 'submit', outcome: 'passed')],
      ),
      const HistoryRun(
        flowId: 'login',
        status: 'failed',
        steps: [HistoryStep(id: 'submit', outcome: 'failed')],
      ),
      const HistoryRun(
        flowId: 'login',
        status: 'completed',
        steps: [HistoryStep(id: 'save', outcome: 'flaky')],
      ),
      const HistoryRun(
        flowId: 'login',
        status: 'completed',
        steps: [HistoryStep(id: 'open', outcome: 'passed')],
      ),
    ]);

    final history = readRunHistory(path);
    expect(history, hasLength(4));
    final flaky = detectFlakySteps(history);
    expect(
      flaky.map((step) => '${step.stepId}:${step.reason}'),
      containsAll([
        'submit:passed and failed across recent runs',
        'save:passed only after retry',
      ]),
    );
    expect(flaky.map((step) => step.stepId), isNot(contains('open')));
  });

  test('watch debounce fires once after the quiet period', () {
    final debounce = WatchDebounce(quiet: const Duration(milliseconds: 400));
    final start = DateTime.utc(2026, 1, 1);
    expect(debounce.takeReady(start), isFalse);

    debounce.note(start);
    debounce.note(start.add(const Duration(milliseconds: 100)));
    expect(
      debounce.takeReady(start.add(const Duration(milliseconds: 300))),
      isFalse,
    );
    expect(
      debounce.takeReady(start.add(const Duration(milliseconds: 500))),
      isTrue,
    );
    expect(
      debounce.takeReady(start.add(const Duration(milliseconds: 900))),
      isFalse,
    );

    debounce.note(start.add(const Duration(seconds: 2)));
    expect(
      debounce.takeReady(start.add(const Duration(milliseconds: 2500))),
      isTrue,
    );
  });
}
