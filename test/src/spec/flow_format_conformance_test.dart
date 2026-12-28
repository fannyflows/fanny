@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs every case under `spec/conformance/cases/` against Fanny.
///
/// Cases are shared fixtures for other SDKs; this test is Fanny's proof that
/// it still implements format 1.0.

Map<String, dynamic> _readCase(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

List<File> _caseFiles() {
  final dir = Directory('spec/conformance/cases');
  if (!dir.existsSync()) return const [];
  return dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

void _registerHandlers(Map<String, dynamic>? handlers) {
  final registry = FlowHandlerRegistry.instance;
  handlers?.forEach((action, raw) {
    final spec = Map<String, dynamic>.from(raw as Map);
    final failTimes = (spec['failTimes'] as num?)?.toInt() ?? 0;
    var failuresLeft = failTimes;
    registry.register(action, (params) async {
      if (failuresLeft > 0) {
        failuresLeft--;
        throw Exception(spec['throws'] as String? ?? 'forced failure');
      }
      if (spec['throws'] is String && failTimes == 0) {
        throw Exception(spec['throws'] as String);
      }
      if (spec['echoParams'] == true) {
        final out = Map<String, dynamic>.from(params);
        final equalKeys = spec['equalKeys'];
        if (equalKeys is List && equalKeys.isNotEmpty) {
          final first = out[equalKeys.first];
          out['equal'] = equalKeys.every((key) => out[key] == first);
        }
        return out;
      }
      final result = spec['result'];
      if (result is Map) return Map<String, dynamic>.from(result);
      return <String, dynamic>{};
    });
  });
}

/// Allowed JSON Schema types for `equals` / `notEquals` from
/// `spec/schema/1.0.json`.
Set<String> _assertionValueTypesFromSchema() {
  final schema =
      jsonDecode(File('spec/schema/1.0.json').readAsStringSync())
          as Map<String, dynamic>;
  final defs = schema[r'$defs'] as Map<String, dynamic>;
  final assertion = defs['assertion'] as Map<String, dynamic>;
  final props = assertion['properties'] as Map<String, dynamic>;
  Set<String> typesOf(String key) {
    final prop = props[key] as Map<String, dynamic>;
    final type = prop['type'];
    expect(
      type,
      isA<List>(),
      reason: 'spec/schema/1.0.json assertion.$key.type must be a type list',
    );
    return (type as List).map((e) => '$e').toSet();
  }

  final equals = typesOf('equals');
  final notEquals = typesOf('notEquals');
  expect(
    equals,
    notEquals,
    reason: 'equals and notEquals must allow the same value types',
  );
  expect(
    equals.contains('null'),
    isFalse,
    reason: 'equals/notEquals must not allow null',
  );
  return equals;
}

/// Assertion values that JSON Schema forbids for `equals` / `notEquals`.
List<String> _schemaAssertionErrors(Map<String, dynamic> catalog) {
  final allowed = _assertionValueTypesFromSchema();
  final errors = <String>[];

  void checkAssertion(Object? rule, String path) {
    if (rule is! Map) return;
    for (final key in ['equals', 'notEquals']) {
      if (!rule.containsKey(key)) continue;
      final value = rule[key];
      final kind = switch (value) {
        null => 'null',
        String() => 'string',
        num() => 'number',
        bool() => 'boolean',
        List() => 'array',
        Map() => 'object',
        _ => value.runtimeType.toString(),
      };
      if (!allowed.contains(kind)) {
        errors.add('$path.$key: $kind is not allowed');
      }
    }
  }

  void walkStep(Object? step, String path) {
    if (step is! Map) return;
    for (final field in ['require', 'expect']) {
      final rules = step[field];
      if (rules is! List) continue;
      for (final (i, rule) in rules.indexed) {
        checkAssertion(rule, '$path.$field[$i]');
      }
    }
  }

  final flows = catalog['flows'];
  if (flows is! List) return errors;
  for (final (fi, flow) in flows.indexed) {
    if (flow is! Map) continue;
    final steps = flow['steps'];
    if (steps is! List) continue;
    for (final (si, step) in steps.indexed) {
      walkStep(step, 'flows[$fi].steps[$si]');
    }
  }
  return errors;
}

Map<String, dynamic> _mergedVars(List<StepResult> completed) {
  final merged = <String, dynamic>{};
  for (final step in completed) {
    merged.addAll(step.extracted);
  }
  return merged;
}

Map<String, dynamic> _prepareCatalog(Map<String, dynamic> catalog) {
  final copy = jsonDecode(jsonEncode(catalog)) as Map<String, dynamic>;
  final other = _otherPlatform();
  void walk(Object? node) {
    if (node is Map) {
      final when = node['when'];
      if (when is Map && when['platform'] == '__other__') {
        when['platform'] = other;
      }
      for (final value in node.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final value in node) {
        walk(value);
      }
    }
  }

  walk(copy);
  return copy;
}

String _otherPlatform() {
  const all = ['ios', 'android', 'web', 'macos', 'windows', 'linux'];
  final current = FlowStepWhen.currentPlatformId();
  return all.firstWhere((p) => p != current, orElse: () => 'ios');
}

List<FlowDefinition> _flowsOf(Map<String, dynamic> catalog) {
  final raw = catalog['flows'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map)
        FlowDefinitionJson.fromJson(Map<String, dynamic>.from(entry)),
  ];
}

Future<({FlowRunnerState state, List<StepResult> completed})> _runOnce({
  required FlowDefinition flow,
  required int? seed,
  required String caseId,
  WidgetTester? tester,
}) async {
  final cubit = FlowRunnerCubit();
  Object? error;
  if (tester != null) {
    var done = false;
    unawaited(
      cubit.runFlow(flow, seed: seed).then(
        (_) => done = true,
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    // Fractional finder timeouts (e.g. 0.2s) and failure captures need the
    // fake clock advanced past their budgets; pump until wall time says stop.
    final watch = Stopwatch()..start();
    while (!done && watch.elapsed < const Duration(seconds: 15)) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue, reason: '$caseId did not finish');
  } else {
    try {
      await cubit.runFlow(flow, seed: seed);
    } catch (e) {
      error = e;
    }
  }
  expect(error, isNull, reason: '$caseId: $error');

  final state = cubit.state;
  final completed = switch (state) {
    FlowRunnerStateFlowCompleted(:final completedSteps) => completedSteps,
    FlowRunnerStateError(:final completedSteps) => completedSteps,
    _ => <StepResult>[],
  };
  await cubit.close();
  return (state: state, completed: completed);
}

Future<void> _runAndAssert({
  required Map<String, dynamic> caseJson,
  required Map<String, dynamic> catalog,
  WidgetTester? tester,
}) async {
  final expectMap = Map<String, dynamic>.from(caseJson['expect'] as Map);
  final caseId = caseJson['id'] as String;
  final format = FannyFlowFormat.of(catalog);

  if (expectMap['schemaError'] == true) {
    final errors = _schemaAssertionErrors(catalog);
    expect(errors, isNotEmpty, reason: caseId);
    return;
  }

  if (expectMap['catalogError'] == true) {
    expect(format.isSupported, isFalse, reason: caseId);
    return;
  }
  expect(format.isSupported, isTrue, reason: caseId);
  if (expectMap['catalogWarning'] == true) {
    expect(format.warning, isNotNull, reason: caseId);
  }

  final flows = _flowsOf(catalog);
  final parsed = expectMap['parsedExtensions'];
  if (parsed is Map) {
    final flow = flows.single;
    final flowNs = List<String>.from((parsed['flow'] as List?) ?? const []);
    final stepNs = List<String>.from((parsed['step'] as List?) ?? const []);
    flowNs.sort();
    stepNs.sort();
    expect(flow.extensions.keys.toList()..sort(), flowNs);
    expect(flow.steps.single.extensions.keys.toList()..sort(), stepNs);
  }

  final runFlowId = caseJson['runFlowId'] as String?;
  if (runFlowId == null) return;

  FlowCatalog.replace(flows);
  _registerHandlers(
    caseJson['handlers'] == null
        ? null
        : Map<String, dynamic>.from(caseJson['handlers'] as Map),
  );

  final flow = FlowCatalog.byId(runFlowId);
  expect(flow, isNotNull, reason: 'missing flow $runFlowId');
  final seed = (caseJson['seed'] as num?)?.toInt();

  final first = await _runOnce(
    flow: flow!,
    seed: seed,
    caseId: caseId,
    tester: tester,
  );
  var state = first.state;
  var completed = first.completed;

  if (expectMap['sameSeedRepeat'] == true) {
    expect(seed, isNotNull, reason: '$caseId needs a seed for sameSeedRepeat');
    final second = await _runOnce(
      flow: flow,
      seed: seed,
      caseId: '$caseId (repeat)',
      tester: tester,
    );
    expect(
      _mergedVars(second.completed),
      _mergedVars(completed),
      reason: '$caseId: same seed must repeat \$random values in-runtime',
    );
    state = second.state;
    completed = second.completed;
  }

  final expectedOutcomes = (expectMap['stepOutcomes'] as List?)
      ?.map((e) => StepOutcome.values.byName('$e'))
      .toList();
  if (expectedOutcomes != null) {
    expect(
      completed.map((s) => s.outcome).toList(),
      expectedOutcomes,
      reason: caseId,
    );
  }

  final expectedFlow = expectMap['flow'] as String?;
  if (expectedFlow == 'pass') {
    expect(state, isA<FlowRunnerStateFlowCompleted>(), reason: caseId);
  } else if (expectedFlow == 'fail') {
    final failed = completed.any(
      (s) =>
          s.outcome == StepOutcome.failed || s.outcome == StepOutcome.blocked,
    );
    expect(
      failed || state is FlowRunnerStateError,
      isTrue,
      reason: caseId,
    );
  }

  final errorContains = expectMap['errorContains'] as String?;
  if (errorContains != null) {
    final messages = <String>[
      if (state is FlowRunnerStateError) state.errorMessage,
      for (final step in completed)
        if (step.errorMessage != null) step.errorMessage!,
    ].join('\n');
    expect(messages, contains(errorContains), reason: caseId);
  }

  final vars = expectMap['vars'];
  if (vars is Map) {
    final merged = _mergedVars(completed);
    vars.forEach((key, value) {
      expect(merged[key], value, reason: '$caseId vars.$key');
    });
  }
}

Widget _uiHarness(Map<String, dynamic> ui) {
  final buttonText = ui['buttonText'] as String?;
  final afterTapText = ui['afterTapText'] as String?;
  final labelText = ui['labelText'] as String?;
  final buttonIdentifier = ui['buttonIdentifier'] as String?;
  return MaterialApp(
    home: _ConformanceUi(
      buttonText: buttonText,
      afterTapText: afterTapText,
      labelText: labelText,
      buttonIdentifier: buttonIdentifier,
    ),
  );
}

final class _ConformanceUi extends StatefulWidget {
  const _ConformanceUi({
    this.buttonText,
    this.afterTapText,
    this.labelText,
    this.buttonIdentifier,
  });

  final String? buttonText;
  final String? afterTapText;
  final String? labelText;
  final String? buttonIdentifier;

  @override
  State<_ConformanceUi> createState() => _ConformanceUiState();
}

final class _ConformanceUiState extends State<_ConformanceUi> {
  var _tapped = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.labelText != null) Text(widget.labelText!),
            if (widget.buttonText != null)
              Semantics(
                identifier: widget.buttonIdentifier,
                button: true,
                child: ElevatedButton(
                  onPressed: () => setState(() => _tapped = true),
                  child: Text(widget.buttonText!),
                ),
              ),
            if (_tapped && widget.afterTapText != null)
              Text(widget.afterTapText!),
          ],
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlowHandlerRegistry.instance.clear();
    FlowCatalog.replace(const []);
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  tearDown(() {
    FlowHandlerRegistry.instance.clear();
    FlowCatalog.replace(const []);
    UiFlowConfig.pace.value = UiFlowPace.fast;
  });

  test('conformance fixtures are present', () {
    expect(
      _caseFiles(),
      isNotEmpty,
      reason: 'run from the package root; expected spec/conformance/cases',
    );
  });

  for (final file in _caseFiles()) {
    final caseJson = _readCase(file);
    final id = caseJson['id'] as String;
    final requires = ((caseJson['requires'] as List?) ?? const [])
        .cast<String>();
    final needsUi = requires.contains('ui');

    if (needsUi) {
      testWidgets('conformance: $id', (tester) async {
        registerFannyUiHandlers(FlowHandlerRegistry.instance);
        final catalog = _prepareCatalog(
          Map<String, dynamic>.from(caseJson['catalog'] as Map),
        );
        final ui = Map<String, dynamic>.from(caseJson['ui'] as Map? ?? {});
        await tester.pumpWidget(_uiHarness(ui));
        await tester.pump();
        await _runAndAssert(
          caseJson: caseJson,
          catalog: catalog,
          tester: tester,
        );
      });
    } else {
      test('conformance: $id', () async {
        final catalog = _prepareCatalog(
          Map<String, dynamic>.from(caseJson['catalog'] as Map),
        );
        await _runAndAssert(caseJson: caseJson, catalog: catalog);
      });
    }
  }
}
