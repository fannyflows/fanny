import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/models/flow_definition.dart';
import 'package:fanny/src/models/step_outcome.dart';
import 'package:fanny/src/models/step_result.dart';
import 'package:fanny/src/ui/fanny_palette.dart';
import 'package:fanny/src/ui/step_presentation.dart';

/// Which captured frame Time Machine projects for the selected step.
enum TimeMachineFrameKind { before, after }

/// Full-screen Execution Time Machine: frame projection + step scrubber.
class UiFlowTimeMachineOverlay extends StatelessWidget {
  const UiFlowTimeMachineOverlay({
    super.key,
    required this.flow,
    required this.completedSteps,
    required this.selectedIndex,
    required this.frameKind,
    required this.onSelectStep,
    required this.onFrameKindChanged,
    required this.onExit,
    required this.stage,
    required this.padding,
    this.panelBottomInset = 8,
  });

  static const panelKey = ValueKey<String>('uiFlowTimeMachinePanel');
  static const exitKey = ValueKey<String>('uiFlowTimeMachineExit');
  static const timelineKey = ValueKey<String>('uiFlowTimeMachineTimeline');
  static const detailKey = ValueKey<String>('uiFlowTimeMachineDetail');
  static const projectionKey = ValueKey<String>('uiFlowTimeMachineProjection');
  static const beforeAfterKey = ValueKey<String>('uiFlowTimeMachineBeforeAfter');
  static const prevKey = ValueKey<String>('uiFlowTimeMachinePrev');
  static const nextKey = ValueKey<String>('uiFlowTimeMachineNext');

  final FlowDefinition flow;
  final List<StepResult> completedSteps;
  final int selectedIndex;
  final TimeMachineFrameKind frameKind;
  final ValueChanged<int> onSelectStep;
  final ValueChanged<TimeMachineFrameKind> onFrameKindChanged;
  final VoidCallback onExit;
  final Size stage;
  final EdgeInsets padding;
  final double panelBottomInset;

  StepResult? get _selected {
    if (selectedIndex < 0 || selectedIndex >= completedSteps.length) {
      return null;
    }
    return completedSteps[selectedIndex];
  }

  FlowStep? get _selectedStep {
    if (selectedIndex < 0 || selectedIndex >= flow.steps.length) return null;
    return flow.steps[selectedIndex];
  }

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final narrow = stage.width < 480;
    final panelWidth = narrow
        ? (stage.width - padding.horizontal - 16).clamp(280.0, stage.width)
        : 420.0;
    final result = _selected;
    final step = _selectedStep;
    final showBeforeAfter = result != null &&
        result.beforeScreenshot != null &&
        result.beforeScreenshot!.isNotEmpty &&
        result.screenshot != null &&
        result.screenshot!.isNotEmpty;

    return MetaData(
      metaData: UiFlowConfig.hudHitTestToken,
      behavior: HitTestBehavior.deferToChild,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _FrameProjection(
              key: projectionKey,
              result: result,
              step: step,
              frameKind: frameKind,
              colors: colors,
            ),
          ),
          Positioned(
            left: padding.left + 8,
            right: padding.right + 8,
            bottom: padding.bottom + panelBottomInset,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: panelWidth),
                child: _TimeMachinePanel(
                  key: panelKey,
                  flow: flow,
                  completedSteps: completedSteps,
                  selectedIndex: selectedIndex,
                  frameKind: frameKind,
                  showBeforeAfter: showBeforeAfter,
                  onSelectStep: onSelectStep,
                  onFrameKindChanged: onFrameKindChanged,
                  onExit: onExit,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FrameProjection extends StatelessWidget {
  const _FrameProjection({
    super.key,
    required this.result,
    required this.step,
    required this.frameKind,
    required this.colors,
  });

  final StepResult? result;
  final FlowStep? step;
  final TimeMachineFrameKind frameKind;
  final FannyColors colors;

  Uint8List? get _pixels {
    final current = result;
    if (current == null) return null;
    if (frameKind == TimeMachineFrameKind.before) {
      final before = current.beforeScreenshot;
      if (before != null && before.isNotEmpty) return before;
    }
    final after = current.screenshot;
    if (after != null && after.isNotEmpty) return after;
    final before = current.beforeScreenshot;
    if (before != null && before.isNotEmpty) return before;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pixels = _pixels;
    if (pixels != null) {
      return ColoredBox(
        color: colors.ink.withValues(alpha: 0.72),
        child: Center(
          child: InteractiveViewer(
            minScale: 0.6,
            maxScale: 3,
            child: StepScreenshotFrame(
              screenshot: pixels,
              targetRect: result?.targetRect,
            ),
          ),
        ),
      );
    }
    return _TargetFallback(
      result: result,
      step: step,
      colors: colors,
    );
  }
}

class _TargetFallback extends StatelessWidget {
  const _TargetFallback({
    required this.result,
    required this.step,
    required this.colors,
  });

  final StepResult? result;
  final FlowStep? step;
  final FannyColors colors;

  @override
  Widget build(BuildContext context) {
    final rect = result?.targetRect;
    return ColoredBox(
      color: colors.ink.withValues(alpha: 0.55),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (rect != null)
            CustomPaint(
              painter: _FallbackTargetPainter(
                rect: rect,
                strokeColor: colors.highlight,
                fillColor: colors.highlight.withValues(alpha: 0.18),
              ),
            ),
          Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.overlaySurface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(
                      FannyPalette.radiusCompact,
                    ),
                    border: Border.all(
                      color: colors.line.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(
                      step == null
                          ? 'No screenshot for this step'
                          : '${step!.action} · no screenshot',
                      style: FannyStyles.bodySmall.copyWith(
                        color: colors.overlayForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FallbackTargetPainter extends CustomPainter {
  _FallbackTargetPainter({
    required this.rect,
    required this.strokeColor,
    required this.fillColor,
  });

  final Map<String, double> rect;
  final Color strokeColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final left = rect['left'];
    final top = rect['top'];
    final width = rect['width'];
    final height = rect['height'];
    if (left == null || top == null || width == null || height == null) {
      return;
    }
    final screenW = rect['screenWidth'] ?? size.width;
    final screenH = rect['screenHeight'] ?? size.height;
    if (screenW <= 0 || screenH <= 0) return;
    final sx = size.width / screenW;
    final sy = size.height / screenH;
    final r = Rect.fromLTWH(left * sx, top * sy, width * sx, height * sy);
    final rr = RRect.fromRectAndRadius(r.inflate(3), const Radius.circular(8));
    canvas.drawRRect(rr, Paint()..color = fillColor);
    canvas.drawRRect(
      rr,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    final center = r.center;
    canvas.drawCircle(
      center,
      5,
      Paint()..color = strokeColor,
    );
  }

  @override
  bool shouldRepaint(covariant _FallbackTargetPainter oldDelegate) =>
      oldDelegate.rect != rect ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.fillColor != fillColor;
}

class _TimeMachinePanel extends StatelessWidget {
  const _TimeMachinePanel({
    super.key,
    required this.flow,
    required this.completedSteps,
    required this.selectedIndex,
    required this.frameKind,
    required this.showBeforeAfter,
    required this.onSelectStep,
    required this.onFrameKindChanged,
    required this.onExit,
  });

  final FlowDefinition flow;
  final List<StepResult> completedSteps;
  final int selectedIndex;
  final TimeMachineFrameKind frameKind;
  final bool showBeforeAfter;
  final ValueChanged<int> onSelectStep;
  final ValueChanged<TimeMachineFrameKind> onFrameKindChanged;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final result = selectedIndex >= 0 && selectedIndex < completedSteps.length
        ? completedSteps[selectedIndex]
        : null;
    final step = selectedIndex >= 0 && selectedIndex < flow.steps.length
        ? flow.steps[selectedIndex]
        : null;

    return Material(
      color: colors.overlaySurface.withValues(alpha: 0.94),
      elevation: 8,
      borderRadius: BorderRadius.circular(FannyPalette.radius),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.history_toggle_off,
                  size: 18,
                  color: colors.overlayForeground,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Time Machine',
                    style: FannyStyles.title.copyWith(
                      color: colors.overlayForeground,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (showBeforeAfter)
                  _BeforeAfterToggle(
                    key: UiFlowTimeMachineOverlay.beforeAfterKey,
                    frameKind: frameKind,
                    onChanged: onFrameKindChanged,
                  ),
                IconButton(
                  key: UiFlowTimeMachineOverlay.exitKey,
                  tooltip: 'Exit Time Machine',
                  onPressed: onExit,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: colors.overlayForeground,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _TimelineScrubber(
              key: UiFlowTimeMachineOverlay.timelineKey,
              completedSteps: completedSteps,
              selectedIndex: selectedIndex,
              onSelectStep: onSelectStep,
            ),
            const SizedBox(height: 8),
            _StepDetailStrip(
              key: UiFlowTimeMachineOverlay.detailKey,
              step: step,
              result: result,
              stepIndex: selectedIndex,
              stepTotal: flow.steps.length,
            ),
          ],
        ),
      ),
    );
  }
}

class _BeforeAfterToggle extends StatelessWidget {
  const _BeforeAfterToggle({
    super.key,
    required this.frameKind,
    required this.onChanged,
  });

  final TimeMachineFrameKind frameKind;
  final ValueChanged<TimeMachineFrameKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.ink.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ToggleChip(
            label: 'Before',
            selected: frameKind == TimeMachineFrameKind.before,
            onTap: () => onChanged(TimeMachineFrameKind.before),
          ),
          _ToggleChip(
            label: 'After',
            selected: frameKind == TimeMachineFrameKind.after,
            onTap: () => onChanged(TimeMachineFrameKind.after),
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: FannyStyles.bodySmall.copyWith(
            color: selected
                ? colors.overlayForeground
                : colors.overlayForeground.withValues(alpha: 0.55),
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

class _TimelineScrubber extends StatefulWidget {
  const _TimelineScrubber({
    super.key,
    required this.completedSteps,
    required this.selectedIndex,
    required this.onSelectStep,
  });

  final List<StepResult> completedSteps;
  final int selectedIndex;
  final ValueChanged<int> onSelectStep;

  @override
  State<_TimelineScrubber> createState() => _TimelineScrubberState();
}

class _TimelineScrubberState extends State<_TimelineScrubber> {
  final ScrollController _controller = ScrollController();

  @override
  void didUpdateWidget(covariant _TimelineScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _ensureVisible() {
    if (!_controller.hasClients) return;
    const chip = 56.0;
    final target = (widget.selectedIndex * chip) -
        (_controller.position.viewportDimension / 2) +
        (chip / 2);
    _controller.animateTo(
      target.clamp(0.0, _controller.position.maxScrollExtent),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  void _scrubAt(Offset local, double width) {
    final count = widget.completedSteps.length;
    if (count == 0 || width <= 0) return;
    final index = (local.dx / width * count).floor().clamp(0, count - 1);
    if (index != widget.selectedIndex) widget.onSelectStep(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final count = widget.completedSteps.length;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              key: UiFlowTimeMachineOverlay.prevKey,
              tooltip: 'Previous step',
              onPressed: widget.selectedIndex <= 0
                  ? null
                  : () => widget.onSelectStep(widget.selectedIndex - 1),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              icon: Icon(
                Icons.chevron_left,
                size: 20,
                color: colors.overlayForeground,
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) {
                      _scrubAt(details.localPosition, constraints.maxWidth);
                    },
                    onTapDown: (details) {
                      _scrubAt(details.localPosition, constraints.maxWidth);
                    },
                    child: SizedBox(
                      height: 64,
                      child: ListView.builder(
                        controller: _controller,
                        scrollDirection: Axis.horizontal,
                        itemCount: count,
                        itemBuilder: (context, index) {
                          final result = widget.completedSteps[index];
                          final selected = index == widget.selectedIndex;
                          return _StepChip(
                            index: index,
                            result: result,
                            selected: selected,
                            onTap: () => widget.onSelectStep(index),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
            IconButton(
              key: UiFlowTimeMachineOverlay.nextKey,
              tooltip: 'Next step',
              onPressed: widget.selectedIndex >= count - 1
                  ? null
                  : () => widget.onSelectStep(widget.selectedIndex + 1),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              icon: Icon(
                Icons.chevron_right,
                size: 20,
                color: colors.overlayForeground,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.index,
    required this.result,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final StepResult result;
  final bool selected;
  final VoidCallback onTap;

  Color _statusColor(FannyColors colors) {
    return switch (result.outcome) {
      StepOutcome.success || StepOutcome.flaky => colors.green,
      StepOutcome.failed || StepOutcome.blocked => colors.warm,
      StepOutcome.skipped => colors.muted,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final status = _statusColor(colors);
    final thumb = result.screenshot ?? result.beforeScreenshot;
    final hasThumb = thumb != null && thumb.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        key: ValueKey<String>('uiFlowTimeMachineStep_$index'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
            border: Border.all(
              color: selected ? colors.highlight : status.withValues(alpha: 0.7),
              width: selected ? 2 : 1,
            ),
            color: colors.ink.withValues(alpha: 0.35),
          ),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(5),
                  ),
                  child: hasThumb
                      ? Image.memory(
                          thumb,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => ColoredBox(
                            color: status.withValues(alpha: 0.25),
                          ),
                        )
                      : ColoredBox(
                          color: colors.ink.withValues(alpha: 0.45),
                          child: Center(
                            child: Icon(
                              Icons.image_not_supported_outlined,
                              size: 16,
                              color: colors.overlayForeground.withValues(
                                alpha: 0.55,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 2),
                color: status.withValues(alpha: 0.85),
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: FannyStyles.bodySmall.copyWith(
                    color: colors.paper,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepDetailStrip extends StatelessWidget {
  const _StepDetailStrip({
    super.key,
    required this.step,
    required this.result,
    required this.stepIndex,
    required this.stepTotal,
  });

  final FlowStep? step;
  final StepResult? result;
  final int stepIndex;
  final int stepTotal;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    if (step == null || result == null) {
      return Text(
        'No steps in this run',
        style: FannyStyles.bodySmall.copyWith(
          color: colors.overlayForeground.withValues(alpha: 0.7),
        ),
      );
    }
    final statusLabel = switch (result!.outcome) {
      StepOutcome.success => 'Passed',
      StepOutcome.flaky => 'Flaky',
      StepOutcome.failed => 'Failed',
      StepOutcome.blocked => 'Blocked',
      StepOutcome.skipped => 'Skipped',
    };
    final ms = result!.duration?.inMilliseconds;
    final curls = result!.curlCommands;
    final error = result!.errorMessage;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.ink.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${stepIndex + 1}/$stepTotal · ${step!.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FannyStyles.bodySmall.copyWith(
                color: colors.overlayForeground,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              [
                step!.action,
                if (ms != null) '${ms}ms',
                statusLabel,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FannyStyles.bodySmall.copyWith(
                color: colors.overlayForeground.withValues(alpha: 0.75),
                fontSize: 11,
              ),
            ),
            if (error != null && error.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: FannyStyles.bodySmall.copyWith(
                  color: const Color(0xFFFECACA),
                  fontSize: 11,
                ),
              ),
            ],
            if (curls.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'HTTP · ${curls.length}',
                style: FannyStyles.bodySmall.copyWith(
                  color: colors.overlayForeground.withValues(alpha: 0.8),
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 2),
              ...curls.take(3).map(
                (curl) => Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    curl,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FannyStyles.bodySmall.copyWith(
                      color: colors.overlayForeground.withValues(alpha: 0.65),
                      fontSize: 10,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
              if (curls.length > 3)
                Text(
                  '+${curls.length - 3} more',
                  style: FannyStyles.bodySmall.copyWith(
                    color: colors.overlayForeground.withValues(alpha: 0.55),
                    fontSize: 10,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
