import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fanny/src/ui/fanny_palette.dart';
import 'package:fanny/src/cubit/flow_runner_state.dart';
import 'package:fanny/src/models/flow_definition.dart';
import 'package:fanny/src/models/step_outcome.dart';
import 'package:fanny/src/models/step_result.dart';
import 'package:fanny/src/engine/fanny_named_screenshots.dart';
import 'package:fanny/src/engine/fanny_secrets.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/ui/flow_cucumber_report.dart';
import 'package:fanny/src/ui/flow_failure_report.dart';
import 'package:fanny/src/ui/flow_junit_report.dart';
import 'package:fanny/src/ui/flow_run_report.dart';
import 'package:fanny/src/ui/flow_step_detail_panel.dart';
import 'package:fanny/src/ui/flow_step_list.dart';
import 'package:fanny/src/ui/step_presentation.dart';
import 'package:fanny/src/ui/ui_flow_time_machine.dart';

class FlowExecutionPanel extends StatefulWidget {
  final FlowDefinition flow;
  final FlowRunnerState state;
  final VoidCallback? onRun;
  final VoidCallback? onStop;
  final ValueChanged<int>? onRerunFrom;
  final Future<void> Function(int stepIndex)? onApplySelectorRepair;
  final Future<void> Function(int stepIndex)? onApplySelectorRepairAndRerun;
  final bool isRunning;
  final int? runAllCurrentIndex;
  final int? runAllTotal;
  final bool compact;
  final VoidCallback? onBack;

  /// Where this flow came from: the asset key it was read from, or the label
  /// the host gave its own catalog. Shown under the name, because "can I fix
  /// this one without shipping a build?" is answered by the answer.
  final String? source;

  /// Finder key for the Time Machine header control. Same string as
  /// `UiFlowHud.timeMachineToggleKey` for a stable public finder API.
  static const timeMachineButtonKey = ValueKey<String>(
    'uiFlowHudTimeMachineToggle',
  );

  const FlowExecutionPanel({
    super.key,
    required this.flow,
    required this.state,
    this.onRun,
    this.onStop,
    this.onRerunFrom,
    this.onApplySelectorRepair,
    this.onApplySelectorRepairAndRerun,
    this.isRunning = false,
    this.runAllCurrentIndex,
    this.runAllTotal,
    this.compact = false,
    this.onBack,
    this.source,
  });

  @override
  State<FlowExecutionPanel> createState() => _FlowExecutionPanelState();
}

class _FlowExecutionPanelState extends State<FlowExecutionPanel> {
  int? _selectedStepIndex;
  bool _detailSheetOpen = false;
  bool _timeMachine = false;
  int _timeMachineIndex = 0;
  TimeMachineFrameKind _timeMachineFrame = TimeMachineFrameKind.after;

  @override
  void initState() {
    super.initState();
    final attention = _attentionStepIndex(widget.state);
    _selectedStepIndex = attention;
    if (widget.compact && attention != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Finished runs prefer Time Machine for the attention step.
        if (_canOpenTimeMachine) {
          _openTimeMachine(attention);
          return;
        }
        _presentCompactDetailSheet(attention);
      });
    }
  }

  @override
  void didUpdateWidget(covariant FlowExecutionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flow.id != widget.flow.id) {
      _selectedStepIndex = null;
      return;
    }
    if (_selectedStepIndex != null &&
        _selectedStepIndex! >= widget.flow.steps.length) {
      _selectedStepIndex = null;
    }

    final attention = _attentionStepIndex(widget.state);
    final previousAttention = _attentionStepIndex(oldWidget.state);
    if (attention != null &&
        attention != previousAttention &&
        (widget.state is FlowRunnerStateFlowCompleted ||
            widget.state is FlowRunnerStateError)) {
      _selectedStepIndex = attention;
      if (widget.compact) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_canOpenTimeMachine) {
            _openTimeMachine(attention);
            return;
          }
          _presentCompactDetailSheet(attention);
        });
      }
    }
  }

  List<StepResult> get _completedSteps {
    return switch (widget.state) {
      FlowRunnerStateRunning(completedSteps: final s) => s,
      FlowRunnerStateStepCompleted(completedSteps: final s) => s,
      FlowRunnerStateFlowCompleted(completedSteps: final s) => s,
      FlowRunnerStateError(completedSteps: final s) => s,
      FlowRunnerStateIdle() => const <StepResult>[],
    };
  }

  bool get _canOpenTimeMachine {
    if (widget.isRunning) return false;
    final finished = widget.state is FlowRunnerStateFlowCompleted ||
        widget.state is FlowRunnerStateError;
    return finished && _completedSteps.isNotEmpty;
  }

  void _openTimeMachine(int index) {
    if (!_canOpenTimeMachine) return;
    final last = _completedSteps.length - 1;
    final clamped = index.clamp(0, last < 0 ? 0 : last);
    if (_detailSheetOpen) {
      Navigator.of(context).maybePop();
    }
    setState(() {
      _selectedStepIndex = clamped;
      _timeMachine = true;
      _timeMachineIndex = clamped;
      _timeMachineFrame = TimeMachineFrameKind.after;
    });
  }

  void _closeTimeMachine() {
    if (!_timeMachine) return;
    setState(() => _timeMachine = false);
  }

  void _onStepSelected(int index) {
    if (_canOpenTimeMachine) {
      _openTimeMachine(index);
      return;
    }

    if (!widget.compact) {
      setState(() {
        _selectedStepIndex = _selectedStepIndex == index ? null : index;
      });
      return;
    }

    if (_detailSheetOpen && _selectedStepIndex == index) {
      Navigator.of(context).maybePop();
      return;
    }

    setState(() => _selectedStepIndex = index);
    _presentCompactDetailSheet(index);
  }

  Future<void> _presentCompactDetailSheet(int index) async {
    if (!mounted) return;
    if (index < 0 || index >= widget.flow.steps.length) return;

    if (_detailSheetOpen) {
      Navigator.of(context).maybePop();
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
    }

    _detailSheetOpen = true;
    final height = MediaQuery.sizeOf(context).height * 0.75;

    await showFannySheet<void>(
      context: context,
      body: SizedBox(
        height: height,
        child: FlowStepDetailPanel(
          step: widget.flow.steps[index],
          stepIndex: index,
          state: widget.state,
          onRerunFrom: widget.isRunning || widget.onRerunFrom == null
              ? null
              : (stepIndex) {
                  Navigator.of(context).maybePop();
                  widget.onRerunFrom!(stepIndex);
                },
          onApplySelectorRepair: widget.isRunning
              ? null
              : widget.onApplySelectorRepair,
          onApplySelectorRepairAndRerun: widget.isRunning
              ? null
              : widget.onApplySelectorRepairAndRerun == null
              ? null
              : (stepIndex) async {
                  Navigator.of(context).maybePop();
                  await widget.onApplySelectorRepairAndRerun!(stepIndex);
                },
          onClose: () => Navigator.of(context).maybePop(),
        ),
      ),
      onClose: () {
        _detailSheetOpen = false;
        if (!mounted) return;
        setState(() => _selectedStepIndex = null);
      },
    );
  }

  int? _attentionStepIndex(FlowRunnerState state) {
    return switch (state) {
      FlowRunnerStateError(:final failedStepIndex) => failedStepIndex,
      FlowRunnerStateFlowCompleted(:final completedSteps) =>
        _lastFailedOrBlocked(completedSteps),
      _ => null,
    };
  }

  int? _lastFailedOrBlocked(List<StepResult> steps) {
    for (var i = steps.length - 1; i >= 0; i--) {
      final outcome = steps[i].outcome;
      if (outcome == StepOutcome.failed || outcome == StepOutcome.blocked) {
        return i;
      }
    }
    return null;
  }

  List<String> get _allCurlCommands {
    return [for (final step in _completedSteps) ...step.curlCommands];
  }

  String? get _progressLabel {
    final total = widget.flow.steps.length;
    if (total == 0) return null;
    final current = switch (widget.state) {
      FlowRunnerStateRunning(:final currentStepIndex) => currentStepIndex + 1,
      FlowRunnerStateStepCompleted(:final completedStepIndex) =>
        completedStepIndex + 1,
      FlowRunnerStateError(:final failedStepIndex) => failedStepIndex + 1,
      FlowRunnerStateFlowCompleted() => total,
      FlowRunnerStateIdle() => null,
    };
    if (current == null) return null;
    return '$current / $total';
  }

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final curls = _allCurlCommands;
    final selectedIndex = _selectedStepIndex;
    final showDetail =
        !widget.compact &&
        !_timeMachine &&
        selectedIndex != null &&
        selectedIndex >= 0 &&
        selectedIndex < widget.flow.steps.length;
    final completed = _completedSteps;

    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Header(
              flow: widget.flow,
              state: widget.state,
              onRun: widget.onRun,
              onStop: widget.onStop,
              isRunning: widget.isRunning,
              curlCommands: curls,
              runAllTotal: widget.runAllTotal,
              progressLabel: _progressLabel,
              onBack: widget.compact ? widget.onBack : null,
              source: widget.source,
              showTimeMachine: _canOpenTimeMachine,
              onOpenTimeMachine: () => _openTimeMachine(0),
            ),
            Divider(height: 1, color: colors.line),
            Expanded(
              child: widget.compact
                  ? FlowStepList(
                      flow: widget.flow,
                      state: widget.state,
                      selectedStepIndex: selectedIndex,
                      compact: true,
                      onStepSelected: _onStepSelected,
                    )
                  : Row(
                      children: [
                        Expanded(
                          flex: showDetail ? 58 : 100,
                          child: FlowStepList(
                            flow: widget.flow,
                            state: widget.state,
                            selectedStepIndex: selectedIndex,
                            onStepSelected: _onStepSelected,
                          ),
                        ),
                        if (showDetail) ...[
                          VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: colors.line,
                          ),
                          Expanded(
                            flex: 42,
                            child: FlowStepDetailPanel(
                              step: widget.flow.steps[selectedIndex],
                              stepIndex: selectedIndex,
                              state: widget.state,
                              onRerunFrom: widget.isRunning
                                  ? null
                                  : widget.onRerunFrom,
                              onApplySelectorRepair: widget.isRunning
                                  ? null
                                  : widget.onApplySelectorRepair,
                              onApplySelectorRepairAndRerun: widget.isRunning
                                  ? null
                                  : widget.onApplySelectorRepairAndRerun,
                              onClose: () =>
                                  setState(() => _selectedStepIndex = null),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            Divider(height: 1, color: colors.line),
            _Footer(
              state: widget.state,
              flowName: widget.flow.name,
              stepCount: widget.flow.steps.length,
              runAllCurrentIndex: widget.runAllCurrentIndex,
              runAllTotal: widget.runAllTotal,
            ),
          ],
        ),
        if (_timeMachine)
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final media = MediaQuery.of(context);
                return UiFlowTimeMachineOverlay(
                  flow: widget.flow,
                  completedSteps: completed,
                  selectedIndex: _timeMachineIndex.clamp(
                    0,
                    completed.isEmpty ? 0 : completed.length - 1,
                  ),
                  frameKind: _timeMachineFrame,
                  onSelectStep: (index) {
                    setState(() {
                      _timeMachineIndex = index;
                      _timeMachineFrame = TimeMachineFrameKind.after;
                      _selectedStepIndex = index;
                    });
                  },
                  onFrameKindChanged: (kind) {
                    setState(() => _timeMachineFrame = kind);
                  },
                  onExit: _closeTimeMachine,
                  stage: Size(constraints.maxWidth, constraints.maxHeight),
                  padding: media.padding,
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Export link for the panel header. Stateful only to block a second tap
/// while the host hook is still working.
class _CucumberHeaderLink extends StatefulWidget {
  const _CucumberHeaderLink({required this.flow, required this.state});

  final FlowDefinition flow;
  final FlowRunnerState state;

  @override
  State<_CucumberHeaderLink> createState() => _CucumberHeaderLinkState();
}

class _CucumberHeaderLinkState extends State<_CucumberHeaderLink> {
  bool _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    final report = FlowCucumberReport.forRun(widget.flow, widget.state);
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      await exportRunFileToHost(
        context,
        fileName: FlowCucumberReport.fileNameFor(widget.flow),
        contents: report,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlowCopyLink(
      text: _exporting ? 'Exporting…' : 'Cucumber',
      iconData: Icons.science_outlined,
      onTap: _export,
    );
  }
}

enum _ExportAction { json, junit, cucumber, screenshots, curl }

class _Header extends StatelessWidget {
  /// Below this width, JSON / JUnit / Cucumber / cURL collapse into one menu
  /// so Run + failure Copy keep room beside the title (phone ~390).
  static const _compactActionsBreakpoint = 420.0;

  final FlowDefinition flow;
  final FlowRunnerState state;
  final VoidCallback? onRun;
  final VoidCallback? onStop;
  final bool isRunning;
  final List<String> curlCommands;
  final int? runAllTotal;
  final String? progressLabel;
  final VoidCallback? onBack;
  final String? source;
  final bool showTimeMachine;
  final VoidCallback? onOpenTimeMachine;

  const _Header({
    required this.flow,
    required this.state,
    required this.onRun,
    required this.onStop,
    required this.isRunning,
    required this.curlCommands,
    required this.runAllTotal,
    required this.progressLabel,
    this.onBack,
    this.source,
    this.showTimeMachine = false,
    this.onOpenTimeMachine,
  });

  bool get _hasJson => FlowRunReport.forRun(flow, state) != null;
  bool get _hasJunit => FlowJunitReport.forRun(flow, state) != null;
  bool get _hasCucumber =>
      UiFlowConfig.exportRunFile != null &&
      FlowCucumberReport.forRun(flow, state) != null;
  bool get _hasScreenshots =>
      UiFlowConfig.exportRunFile != null && FannyNamedScreenshots.isNotEmpty;
  bool get _hasCurl => curlCommands.isNotEmpty;
  bool get _hasExports =>
      _hasJson ||
      _hasJunit ||
      _hasCucumber ||
      _hasScreenshots ||
      _hasCurl;
  bool get _hasFailureCopy => FlowFailureReport.forRun(flow, state) != null;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < _compactActionsBreakpoint;
          return ValueListenableBuilder<int>(
            valueListenable: FannyNamedScreenshots.generation,
            builder: (context, _, __) {
              return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: 'Back to flows',
                  onPressed: onBack,
                  icon: Icon(
                    Icons.arrow_back,
                    size: 18,
                    color: colors.ink,
                  ),
                ),
              Expanded(child: _titleBlock(colors)),
              const SizedBox(width: 8),
              if (_hasFailureCopy) ...[
                FlowCopyLink(
                  text: 'Copy',
                  iconData: Icons.copy_outlined,
                  onTap: () {
                    final report = FlowFailureReport.forRun(flow, state);
                    if (report == null) return;
                    copyStepClipboard(
                      context,
                      report,
                      'Failure report copied',
                    );
                  },
                ),
                const SizedBox(width: 8),
              ],
              if (_hasExports) ...[
                if (compact)
                  _ExportCopyMenu(
                    compact: true,
                    hasJson: _hasJson,
                    hasJunit: _hasJunit,
                    hasCucumber: _hasCucumber,
                    hasScreenshots: _hasScreenshots,
                    hasCurl: _hasCurl,
                    onSelected: (action) =>
                        _onExportSelected(context, action),
                  )
                else ...[
                  if (_hasJson) ...[
                    FlowCopyLink(
                      text: 'JSON',
                      iconData: Icons.data_object_outlined,
                      onTap: () =>
                          _onExportSelected(context, _ExportAction.json),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_hasJunit) ...[
                    FlowCopyLink(
                      text: 'JUnit',
                      iconData: Icons.assignment_outlined,
                      onTap: () =>
                          _onExportSelected(context, _ExportAction.junit),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_hasCucumber) ...[
                    _CucumberHeaderLink(flow: flow, state: state),
                    const SizedBox(width: 8),
                  ],
                  if (_hasScreenshots) ...[
                    _ScreenshotsHeaderLink(),
                    const SizedBox(width: 8),
                  ],
                  if (_hasCurl) ...[
                    FlowCopyLink(
                      text: 'cURL',
                      iconData: Icons.copy_all_outlined,
                      onTap: () =>
                          _onExportSelected(context, _ExportAction.curl),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
                if (compact) const SizedBox(width: 8),
              ],
              if (showTimeMachine && onOpenTimeMachine != null) ...[
                if (compact)
                  IconButton(
                    key: FlowExecutionPanel.timeMachineButtonKey,
                    tooltip: 'Time Machine',
                    onPressed: onOpenTimeMachine,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    icon: Icon(
                      Icons.history,
                      size: 16,
                      color: colors.blue,
                    ),
                  )
                else
                  FlowCopyLink(
                    key: FlowExecutionPanel.timeMachineButtonKey,
                    text: 'Time Machine',
                    iconData: Icons.history,
                    onTap: onOpenTimeMachine!,
                  ),
                const SizedBox(width: 8),
              ],
              if (isRunning)
                FannyAction(
                  text: runAllTotal != null ? 'Stop all' : 'Stop',
                  icon: Icons.stop_outlined,
                  filled: false,
                  onPressed: onStop,
                )
              else
                FannyAction(
                  text: 'Run',
                  icon: Icons.play_arrow_outlined,
                  onPressed: onRun,
                ),
            ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _titleBlock(FannyColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: flow.name,
                      style: FannyStyles.title.copyWith(color: colors.ink),
                    ),
                    if (progressLabel != null)
                      TextSpan(
                        text: '  $progressLabel',
                        style: FannyStyles.caption.copyWith(
                          color: colors.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (flow.mutates) ...[
              const SizedBox(width: 8),
              _HeaderWriteBadge(colors: colors),
            ],
          ],
        ),
        if (flow.description.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            flow.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FannyStyles.caption.copyWith(color: colors.muted),
          ),
        ],
        if (source != null) ...[
          const SizedBox(height: 2),
          Row(
            children: [
              Icon(
                source!.endsWith('.json')
                    ? Icons.folder_outlined
                    : Icons.cloud_outlined,
                size: 11,
                color: colors.muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  source!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FannyStyles.caption.copyWith(
                    color: colors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _onExportSelected(
    BuildContext context,
    _ExportAction action,
  ) async {
    switch (action) {
      case _ExportAction.json:
        final report = FlowRunReport.forRun(flow, state);
        if (report == null) return;
        copyStepClipboard(context, report, 'Run report copied');
      case _ExportAction.junit:
        final report = FlowJunitReport.forRun(flow, state);
        if (report == null) return;
        copyStepClipboard(context, report, 'JUnit report copied');
      case _ExportAction.cucumber:
        final report = FlowCucumberReport.forRun(flow, state);
        if (report == null) return;
        await exportRunFileToHost(
          context,
          fileName: FlowCucumberReport.fileNameFor(flow),
          contents: report,
        );
      case _ExportAction.screenshots:
        await exportNamedScreenshotsToHost(context);
      case _ExportAction.curl:
        await Clipboard.setData(
          ClipboardData(
            text: FannySecrets.mask(curlCommands.join('\n\n')),
          ),
        );
        if (!context.mounted) return;
        showFannyNotice(
          context,
          title: 'All cURL commands copied',
          duration: const Duration(seconds: 2),
        );
    }
  }
}

/// Same pattern as [_CucumberHeaderLink]: host file export for named PNGs.
class _ScreenshotsHeaderLink extends StatefulWidget {
  @override
  State<_ScreenshotsHeaderLink> createState() => _ScreenshotsHeaderLinkState();
}

class _ScreenshotsHeaderLinkState extends State<_ScreenshotsHeaderLink> {
  bool _exporting = false;

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await exportNamedScreenshotsToHost(context);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlowCopyLink(
      text: _exporting ? 'Exporting…' : 'Screenshots',
      iconData: Icons.photo_outlined,
      onTap: _export,
    );
  }
}

class _ExportCopyMenu extends StatelessWidget {
  const _ExportCopyMenu({
    required this.hasJson,
    required this.hasJunit,
    required this.hasCucumber,
    required this.hasScreenshots,
    required this.hasCurl,
    required this.onSelected,
    this.compact = false,
  });

  final bool compact;
  final bool hasJson;
  final bool hasJunit;
  final bool hasCucumber;
  final bool hasScreenshots;
  final bool hasCurl;
  final ValueChanged<_ExportAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    return PopupMenuButton<_ExportAction>(
      tooltip: 'Export / Copy',
      onSelected: onSelected,
      itemBuilder: (context) => [
        if (hasJson)
          const PopupMenuItem(
            value: _ExportAction.json,
            child: Text('JSON'),
          ),
        if (hasJunit)
          const PopupMenuItem(
            value: _ExportAction.junit,
            child: Text('JUnit'),
          ),
        if (hasCucumber)
          const PopupMenuItem(
            value: _ExportAction.cucumber,
            child: Text('Cucumber'),
          ),
        if (hasScreenshots)
          const PopupMenuItem(
            value: _ExportAction.screenshots,
            child: Text('Screenshots'),
          ),
        if (hasCurl)
          const PopupMenuItem(
            value: _ExportAction.curl,
            child: Text('cURL'),
          ),
      ],
      child: compact
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Icon(
                Icons.ios_share_outlined,
                size: 18,
                color: colors.blue,
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.ios_share_outlined,
                    size: 14,
                    color: colors.blue,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Export / Copy',
                    style: FannyStyles.bodySmall.copyWith(
                      color: colors.blue,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _HeaderWriteBadge extends StatelessWidget {
  const _HeaderWriteBadge({required this.colors});

  final FannyColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
        border: Border.all(color: colors.line),
      ),
      child: Text(
        'Write',
        style: FannyStyles.caption.copyWith(
          color: colors.mutedStrong,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final FlowRunnerState state;
  final String flowName;
  final int stepCount;
  final int? runAllCurrentIndex;
  final int? runAllTotal;

  const _Footer({
    required this.state,
    required this.flowName,
    required this.stepCount,
    required this.runAllCurrentIndex,
    required this.runAllTotal,
  });

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final runAllIndex = runAllCurrentIndex;
    final runAllTotal = this.runAllTotal;
    final stepLabel = '$stepCount ${stepCount == 1 ? 'step' : 'steps'}';
    final (
      message,
      color,
    ) = runAllIndex != null && runAllTotal != null && runAllTotal > 0
        ? (
            'Running ${runAllIndex + 1} of $runAllTotal · $flowName',
            colors.mutedStrong,
          )
        : switch (state) {
            FlowRunnerStateIdle() => (
              'Ready · $stepLabel',
              colors.muted,
            ),
            FlowRunnerStateRunning(currentStepIndex: final i) => (
              'Running step ${i + 1}',
              colors.mutedStrong,
            ),
            FlowRunnerStateStepCompleted(completedStepIndex: final i) => (
              'Step ${i + 1} completed',
              colors.muted,
            ),
            FlowRunnerStateFlowCompleted(completedSteps: final steps) =>
              _completedFooter(steps, colors),
            FlowRunnerStateError(
              failedStepIndex: final i,
              errorMessage: final msg,
            ) =>
              ('Step ${i + 1} failed: $msg', colors.warm),
          };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SelectableText(
        message,
        style: FannyStyles.caption.copyWith(color: color),
      ),
    );
  }

  static (String, Color) _completedFooter(
    List<StepResult> steps,
    FannyColors colors,
  ) {
    final failed = steps.where((s) => s.outcome == StepOutcome.failed).length;
    final blocked = steps.where((s) => s.outcome == StepOutcome.blocked).length;
    final skipped = steps.where((s) => s.outcome == StepOutcome.skipped).length;
    final flaky = steps.where((s) => s.outcome == StepOutcome.flaky).length;
    if (failed == 0 && blocked == 0 && skipped == 0 && flaky == 0) {
      return ('Flow completed (${steps.length} steps)', colors.green);
    }
    final parts = <String>[
      if (failed > 0) '$failed failed',
      if (blocked > 0) '$blocked blocked',
      if (skipped > 0) '$skipped skipped',
      if (flaky > 0) '$flaky flaky',
    ];
    final color = failed > 0 || blocked > 0 ? colors.warm : colors.muted;
    return (
      'Flow finished with ${parts.join(', ')} (${steps.length} steps)',
      color,
    );
  }
}
