import 'package:fanny/src/cubit/flow_runner_state.dart';
import 'package:fanny/src/engine/fanny_secrets.dart';
import 'package:fanny/src/models/flow_definition.dart';
import 'package:fanny/src/models/step_outcome.dart';
import 'package:fanny/src/models/step_result.dart';

/// JUnit XML for a completed (or in-progress) run or batch. No PNG payloads.
abstract final class FlowJunitReport {
  /// JUnit XML for a single run, or null when nothing has run yet.
  static String? forRun(FlowDefinition flow, FlowRunnerState state) {
    final steps = _completed(state);
    if (steps.isEmpty && state is FlowRunnerStateIdle) return null;
    return forBatch({flow: state});
  }

  /// Consolidated JUnit XML for a batch: one `<testsuite>` per flow inside
  /// a single `<testsuites>` document, or null when no flow has run.
  static String? forBatch(Map<FlowDefinition, FlowRunnerState> runs) {
    final entries = [
      for (final entry in runs.entries)
        if (_completed(entry.value).isNotEmpty ||
            entry.value is! FlowRunnerStateIdle)
          entry,
    ];
    if (entries.isEmpty) return null;

    var totalTests = 0;
    var totalFailures = 0;
    var totalErrors = 0;
    var totalSkipped = 0;
    var totalMs = 0;
    final suites = StringBuffer();

    for (final entry in entries) {
      final suite = _buildSuite(entry.key, entry.value);
      totalTests += suite.tests;
      totalFailures += suite.failures;
      totalErrors += suite.errors;
      totalSkipped += suite.skipped;
      totalMs += suite.totalMs;
      suites.write(suite.xml);
    }

    final totalTime = (totalMs / 1000).toStringAsFixed(3);
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<testsuites tests="$totalTests" failures="$totalFailures" '
        'errors="$totalErrors" skipped="$totalSkipped" time="$totalTime">',
      )
      ..write(suites)
      ..writeln('</testsuites>');
    return FannySecrets.mask(buffer.toString());
  }

  static _SuiteStats _buildSuite(FlowDefinition flow, FlowRunnerState state) {
    final steps = _completed(state);
    var failures = 0;
    var errors = 0;
    var skipped = 0;
    var totalMs = 0;
    final cases = StringBuffer();

    for (var i = 0; i < flow.steps.length; i++) {
      final step = flow.steps[i];
      final result = i < steps.length ? steps[i] : null;
      final ms = result?.duration?.inMilliseconds ?? 0;
      totalMs += ms;
      final time = (ms / 1000).toStringAsFixed(3);
      final name = _xml(step.name.isEmpty ? step.id : step.name);
      final classname = _xml(flow.id);

      cases.writeln(
        '    <testcase classname="$classname" name="$name" time="$time">',
      );

      switch (result?.outcome) {
        case StepOutcome.failed:
          failures++;
          final message = _xml(result!.errorMessage ?? 'failed');
          cases.writeln('      <failure message="$message"/>');
        case StepOutcome.blocked:
          errors++;
          final message = _xml(result!.errorMessage ?? 'blocked');
          cases.writeln('      <error message="$message"/>');
        case StepOutcome.skipped:
          skipped++;
          cases.writeln('      <skipped/>');
        case StepOutcome.flaky:
          final raw = result!.errorMessage?.trim();
          final message = _xml(
            raw != null && raw.isNotEmpty ? raw : 'passed after retry',
          );
          cases
            ..writeln('      <properties>')
            ..writeln('        <property name="flaky" value="true"/>')
            ..writeln('      </properties>')
            ..writeln('      <flakyFailure message="$message"/>');
        case StepOutcome.success:
        case null:
          break;
      }

      final output = _stepOutput(result);
      if (output != null) {
        cases.writeln('      <system-out>${_xml(output)}</system-out>');
      }

      cases.writeln('    </testcase>');
    }

    final suiteTime = (totalMs / 1000).toStringAsFixed(3);
    final suiteName = _xml(flow.name.isEmpty ? flow.id : flow.name);
    final xml = StringBuffer()
      ..writeln(
        '  <testsuite name="$suiteName" tests="${flow.steps.length}" '
        'failures="$failures" errors="$errors" skipped="$skipped" '
        'time="$suiteTime">',
      )
      ..write(cases)
      ..writeln('  </testsuite>');

    return _SuiteStats(
      xml: xml.toString(),
      tests: flow.steps.length,
      failures: failures,
      errors: errors,
      skipped: skipped,
      totalMs: totalMs,
    );
  }

  static List<StepResult> _completed(FlowRunnerState state) {
    return switch (state) {
      FlowRunnerStateRunning(:final completedSteps) => completedSteps,
      FlowRunnerStateStepCompleted(:final completedSteps) => completedSteps,
      FlowRunnerStateFlowCompleted(:final completedSteps) => completedSteps,
      FlowRunnerStateError(:final completedSteps) => completedSteps,
      FlowRunnerStateIdle() => const [],
    };
  }

  static String? _stepOutput(StepResult? result) {
    if (result == null) return null;
    if (result.appLogs.isEmpty && result.appErrors.isEmpty) return null;
    final buffer = StringBuffer();
    if (result.appErrors.isNotEmpty) {
      buffer.writeln('App errors:');
      buffer.writeln(result.appErrors.join('\n\n'));
    }
    if (result.appLogs.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.writeln('App logs:');
      buffer.write(result.appLogs.join('\n'));
    }
    return buffer.toString();
  }

  static String _xml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}

final class _SuiteStats {
  const _SuiteStats({
    required this.xml,
    required this.tests,
    required this.failures,
    required this.errors,
    required this.skipped,
    required this.totalMs,
  });

  final String xml;
  final int tests;
  final int failures;
  final int errors;
  final int skipped;
  final int totalMs;
}
