import 'dart:convert';
import 'dart:typed_data';

import 'package:fanny/src/cubit/flow_runner_state.dart';
import 'package:fanny/src/engine/fanny_secrets.dart';
import 'package:fanny/src/models/flow_definition.dart';
import 'package:fanny/src/models/step_result.dart';

/// Step-by-step guide for a completed flow run.
///
/// Markdown embeds each step screenshot as a data URI. HTML is self-contained
/// and draws a box over the target widget when the screenshot and bounds are
/// both present. Registered secrets are replaced with `***` in titles,
/// captions and step descriptions. Screenshot bytes are left unchanged.
abstract final class FlowStepGuide {
  /// Markdown guide, or null when the run has not finished with a step.
  static String? markdownForRun(FlowDefinition flow, FlowRunnerState state) {
    if (!_finished(state)) return null;
    final steps = _completed(state);
    if (steps.isEmpty) return null;
    final buffer = StringBuffer()
      ..writeln('# ${_text(flow.name)}')
      ..writeln()
      ..writeln(_text(_statusLine(flow, state)));
    if (flow.description.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(_text(flow.description.trim()));
    }
    for (var i = 0; i < flow.steps.length; i++) {
      final step = flow.steps[i];
      final result = i < steps.length ? steps[i] : null;
      buffer
        ..writeln()
        ..writeln('## ${i + 1}. ${_text(_stepTitle(step))}')
        ..writeln()
        ..writeln(_text(_stepCaption(step, result)));
      final shot = result?.screenshot;
      if (shot != null && shot.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln(
            '![${_text('Step ${i + 1}. ${_stepTitle(step)}')}]'
            '(data:image/png;base64,${base64Encode(shot)})',
          );
      }
      final bounds = _boundsCaption(result);
      if (bounds != null) {
        buffer
          ..writeln()
          ..writeln(_text(bounds));
      }
    }
    return buffer.toString();
  }

  /// Self-contained HTML guide, or null when the run has not finished with a step.
  static String? htmlForRun(FlowDefinition flow, FlowRunnerState state) {
    if (!_finished(state)) return null;
    final steps = _completed(state);
    if (steps.isEmpty) return null;
    final buffer = StringBuffer()
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="en">')
      ..writeln('<head>')
      ..writeln('<meta charset="utf-8">')
      ..writeln('<title>${_html(flow.name)}</title>')
      ..writeln('<style>')
      ..writeln(
        'body{font:16px/1.45 system-ui,sans-serif;margin:32px auto;'
        'max-width:720px;color:#1c1917;padding:0 16px}',
      )
      ..writeln('h1{font-size:28px;margin:0 0 8px}')
      ..writeln('h2{font-size:18px;margin:28px 0 6px}')
      ..writeln('.meta,.caption{color:#57534e}')
      ..writeln(
        '.shot{position:relative;display:inline-block;max-width:100%;'
        'margin-top:12px}',
      )
      ..writeln('.shot img{display:block;max-width:100%;height:auto}')
      ..writeln(
        '.target{position:absolute;border:2px solid #c2410c;'
        'box-sizing:border-box;pointer-events:none}',
      )
      ..writeln('</style>')
      ..writeln('</head>')
      ..writeln('<body>')
      ..writeln('<h1>${_html(flow.name)}</h1>')
      ..writeln('<p class="meta">${_html(_statusLine(flow, state))}</p>');
    if (flow.description.trim().isNotEmpty) {
      buffer.writeln('<p>${_html(flow.description.trim())}</p>');
    }
    for (var i = 0; i < flow.steps.length; i++) {
      final step = flow.steps[i];
      final result = i < steps.length ? steps[i] : null;
      buffer
        ..writeln('<section>')
        ..writeln('<h2>${i + 1}. ${_html(_stepTitle(step))}</h2>')
        ..writeln(
          '<p class="caption">${_html(_stepCaption(step, result))}</p>',
        );
      final shot = result?.screenshot;
      if (shot != null && shot.isNotEmpty) {
        buffer.writeln('<div class="shot">');
        buffer.writeln(
          '<img alt="${_html('Step ${i + 1}. ${_stepTitle(step)}')}" '
          'src="data:image/png;base64,${base64Encode(shot)}">',
        );
        final box = highlightBox(shot, result?.targetRect);
        if (box != null) {
          buffer.writeln(
            '<span class="target" style="left:${box.left}%;top:${box.top}%;'
            'width:${box.width}%;height:${box.height}%"></span>',
          );
        }
        buffer.writeln('</div>');
      }
      buffer.writeln('</section>');
    }
    buffer
      ..writeln('</body>')
      ..writeln('</html>');
    return buffer.toString();
  }

  /// `fanny-<flow-id>-guide.md` or `fanny-<flow-id>-guide.html`.
  static String fileNameFor(FlowDefinition flow, {required bool html}) {
    final slug = flow.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
    final safe = slug.isEmpty ? 'flow' : slug;
    return 'fanny-$safe-guide.${html ? 'html' : 'md'}';
  }

  /// Target box as percentages of the screenshot, or null when it cannot
  /// be placed.
  static GuideHighlight? highlightBox(
    Uint8List png,
    Map<String, double>? targetRect,
  ) {
    if (targetRect == null) return null;
    final left = targetRect['left'];
    final top = targetRect['top'];
    final width = targetRect['width'];
    final height = targetRect['height'];
    if (left == null || top == null || width == null || height == null) {
      return null;
    }
    if (width <= 0 || height <= 0) return null;
    final screenWidth = targetRect['screenWidth'];
    final screenHeight = targetRect['screenHeight'];
    final size = pngSize(png);
    final basisWidth = (screenWidth != null && screenWidth > 0)
        ? screenWidth
        : size?.width.toDouble();
    final basisHeight = (screenHeight != null && screenHeight > 0)
        ? screenHeight
        : size?.height.toDouble();
    if (basisWidth == null ||
        basisHeight == null ||
        basisWidth <= 0 ||
        basisHeight <= 0) {
      return null;
    }
    return GuideHighlight(
      left: _pct(left, basisWidth),
      top: _pct(top, basisHeight),
      width: _pct(width, basisWidth),
      height: _pct(height, basisHeight),
    );
  }

  /// PNG width and height from the IHDR chunk, or null when [png] is not a PNG.
  static ({int width, int height})? pngSize(Uint8List png) {
    if (png.length < 24) return null;
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    for (var i = 0; i < signature.length; i++) {
      if (png[i] != signature[i]) return null;
    }
    final width = _u32(png, 16);
    final height = _u32(png, 20);
    if (width <= 0 || height <= 0) return null;
    return (width: width, height: height);
  }
}

/// Highlight rectangle as percentages of the screenshot.
final class GuideHighlight {
  const GuideHighlight({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final String left;
  final String top;
  final String width;
  final String height;
}

String _stepTitle(FlowStep step) {
  final name = step.name.trim();
  return name.isEmpty ? step.action : name;
}

String _stepCaption(FlowStep step, StepResult? result) {
  final outcome = result?.outcome.name ?? 'not run';
  final parts = <String>[step.action, outcome];
  final error = result?.errorMessage?.trim();
  if (error != null && error.isNotEmpty) parts.add(error);
  return parts.join(' · ');
}

String _statusLine(FlowDefinition flow, FlowRunnerState state) {
  final status = switch (state) {
    FlowRunnerStateFlowCompleted() => 'completed',
    FlowRunnerStateError() => 'error',
    _ => 'in progress',
  };
  return '${flow.steps.length} steps · $status';
}

String? _boundsCaption(StepResult? result) {
  final rect = result?.targetRect;
  if (rect == null) return null;
  final left = rect['left'];
  final top = rect['top'];
  final width = rect['width'];
  final height = rect['height'];
  if (left == null || top == null || width == null || height == null) {
    return null;
  }
  return 'Target: left ${_num(left)}, top ${_num(top)}, '
      '${_num(width)}×${_num(height)}';
}

String _num(double value) {
  if (value == value.roundToDouble()) return '${value.round()}';
  return value.toStringAsFixed(1);
}

String _pct(double value, double basis) {
  final pct = (value / basis) * 100;
  final clamped = pct.clamp(0, 100);
  return clamped.toStringAsFixed(2);
}

String _text(String value) => FannySecrets.mask(value);

String _html(String value) {
  return FannySecrets.mask(value)
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}

int _u32(Uint8List bytes, int offset) {
  return (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];
}

bool _finished(FlowRunnerState state) =>
    state is FlowRunnerStateFlowCompleted || state is FlowRunnerStateError;

List<StepResult> _completed(FlowRunnerState state) {
  return switch (state) {
    FlowRunnerStateRunning(:final completedSteps) => completedSteps,
    FlowRunnerStateStepCompleted(:final completedSteps) => completedSteps,
    FlowRunnerStateFlowCompleted(:final completedSteps) => completedSteps,
    FlowRunnerStateError(:final completedSteps) => completedSteps,
    FlowRunnerStateIdle() => const [],
  };
}
