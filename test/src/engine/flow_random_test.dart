@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

import '../../../bin/fanny_ci.dart';

FlowTokenScope _scope(int seed) {
  final random = FlowRandom(seed);
  return FlowTokenScope.run(
    vars: const {},
    steps: const [],
    timestamp: '1',
    random: random,
  );
}

void main() {
  tearDown(() => UiFlowConfig.randomSeed = null);

  test('the same seed draws the same \$random values', () {
    final first = _scope(42);
    final second = _scope(42);
    for (final name in FlowRandom.names) {
      final token = '\$random.$name';
      expect(
        FlowTokenResolver.resolveString(token, first),
        FlowTokenResolver.resolveString(token, second),
        reason: token,
      );
    }
  });

  test('different seeds draw different uuids', () {
    final a = FlowTokenResolver.resolveString(r'$random.uuid', _scope(1));
    final b = FlowTokenResolver.resolveString(r'$random.uuid', _scope(2));
    expect(a, isNot(b));
  });

  test('every \$random token resolves to its documented shape', () {
    final scope = _scope(7);
    final uuid = FlowTokenResolver.resolveString(r'$random.uuid', scope);
    final email = FlowTokenResolver.resolveString(r'$random.email', scope);
    final number = FlowTokenResolver.resolveString(r'$random.int', scope);
    final digits = FlowTokenResolver.resolveString(r'$random.digits', scope);
    final word = FlowTokenResolver.resolveString(r'$random.word', scope);
    final name = FlowTokenResolver.resolveString(r'$random.name', scope);

    expect(
      uuid,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(email, matches(RegExp(r'^[a-z]+[0-9]{4}@example\.com$')));
    expect(number, isA<int>());
    expect(number, inInclusiveRange(0, 999999));
    expect(digits, matches(RegExp(r'^[0-9]{6}$')));
    expect(word, matches(RegExp(r'^[a-z]+$')));
    expect(name, matches(RegExp(r'^[A-Z][a-z]+ [A-Z][a-z]+$')));
  });

  test('a whole \$random.int keeps its number type', () {
    final value = FlowTokenResolver.resolveString(r'$random.int', _scope(3));
    expect(value, isA<int>());
    final text = FlowTokenResolver.resolveString(r'n=$random.int', _scope(3));
    expect(text, startsWith('n='));
  });

  test(r'$vars.random stays a flow var', () {
    final scope = FlowTokenScope.run(
      vars: const {'random': 'kept'},
      steps: const [],
      timestamp: '1',
      random: FlowRandom(1),
    );
    expect(FlowTokenResolver.resolveString(r'$vars.random', scope), 'kept');
  });

  test('an unknown \$random name fails and names the set', () {
    expect(
      () => FlowTokenResolver.resolveString(r'$random.nope', _scope(1)),
      throwsA(
        isA<InterpolationException>().having(
          (e) => e.message,
          'message',
          contains('uuid'),
        ),
      ),
    );
  });

  test('lint rejects an unknown \$random token', () {
    final issues = FlowCatalogLint.run({
      'flows.json': {
        'flows': [
          {
            'id': 'signup',
            'name': 'Signup',
            'steps': [
              {
                'id': 'email',
                'name': 'Email',
                'action': 'ui.enterText',
                'params': {'key': 'emailField', 'text': r'$random.nope'},
              },
            ],
          },
        ],
      },
    });
    expect(issues.map((issue) => issue.rule), contains('unknown-random'));
  });

  test('a run records its seed and repeats \$random values', () async {
    FlowHandlerRegistry.instance.clear();
    addTearDown(FlowHandlerRegistry.instance.clear);
    final seen = <String>[];
    FlowHandlerRegistry.instance.register('test.echo', (params) async {
      seen.add('${params['email']}');
      return {'ok': true};
    });

    const flow = FlowDefinition(
      id: 'random_email',
      name: 'Random email',
      steps: [
        FlowStep(
          id: 'type',
          name: 'Type email',
          action: 'test.echo',
          params: {'email': r'$random.email'},
        ),
      ],
    );

    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);
    await cubit.runFlow(flow, seed: 99);
    final first = seen.single;
    final report = FlowRunReport.forRun(flow, cubit.state);
    expect(cubit.state.seed, 99);
    expect(report, contains('"seed": 99'));

    seen.clear();
    await cubit.runFlow(flow, seed: 99);
    expect(seen.single, first);

    seen.clear();
    await cubit.runFlow(flow, seed: 100);
    expect(seen.single, isNot(first));
  });

  test('fanny_ci accepts --seed', () {
    final parsed = parseFannyCiArgs([
      '--vm-service-uri=http://127.0.0.1:1/',
      '--seed=42',
    ]);
    expect(parsed, isA<FannyCiOptions>());
    expect((parsed as FannyCiOptions).seed, 42);
  });
}
