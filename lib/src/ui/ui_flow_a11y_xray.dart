import 'package:flutter/material.dart';
import 'package:fanny/src/engine/a11y_auditor.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/ui/fanny_palette.dart';

/// Full-screen Accessibility X-Ray: issue boxes + summary panel.
class UiFlowA11yXrayOverlay extends StatelessWidget {
  const UiFlowA11yXrayOverlay({
    super.key,
    required this.report,
    required this.visibleKinds,
    required this.selectedIndex,
    required this.onSelectFinding,
    required this.onToggleKind,
    required this.onRescan,
    required this.onExit,
    required this.stage,
    required this.padding,
    this.panelBottomInset = 8,
  });

  static const panelKey = ValueKey<String>('uiFlowA11yXrayPanel');
  static const exitKey = ValueKey<String>('uiFlowA11yXrayExit');
  static const rescanKey = ValueKey<String>('uiFlowA11yXrayRescan');
  static const paintKey = ValueKey<String>('uiFlowA11yXrayPaint');

  final A11yAuditReport? report;
  final Set<A11yIssueKind> visibleKinds;
  final int? selectedIndex;
  final ValueChanged<int> onSelectFinding;
  final ValueChanged<A11yIssueKind> onToggleKind;
  final VoidCallback onRescan;
  final VoidCallback onExit;
  final Size stage;
  final EdgeInsets padding;
  final double panelBottomInset;

  static Color colorFor(A11yIssueKind kind, FannyColors colors) {
    return switch (kind) {
      A11yIssueKind.touchTarget => colors.warm,
      A11yIssueKind.missingLabel => colors.highlight,
      A11yIssueKind.lowContrast => const Color(0xFFCA8A04),
    };
  }

  static String shortLabel(A11yIssueKind kind) {
    return switch (kind) {
      A11yIssueKind.touchTarget => 'Touch',
      A11yIssueKind.missingLabel => 'Label',
      A11yIssueKind.lowContrast => 'Contrast',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final narrow = stage.width < 480;
    final panelWidth = narrow
        ? (stage.width - padding.horizontal - 16).clamp(280.0, stage.width)
        : 380.0;
    final findings = report?.findings ?? const <A11yFinding>[];
    final visible = <(int, A11yFinding)>[
      for (var i = 0; i < findings.length; i++)
        if (visibleKinds.contains(findings[i].kind)) (i, findings[i]),
    ];

    return MetaData(
      metaData: UiFlowConfig.hudHitTestToken,
      behavior: HitTestBehavior.deferToChild,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: _A11yBoxesLayer(
                key: paintKey,
                findings: visible,
                selectedIndex: selectedIndex,
                colors: colors,
              ),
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
                child: _A11ySummaryPanel(
                  key: panelKey,
                  report: report,
                  visibleKinds: visibleKinds,
                  visibleFindings: visible,
                  selectedIndex: selectedIndex,
                  onSelectFinding: onSelectFinding,
                  onToggleKind: onToggleKind,
                  onRescan: onRescan,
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

class _A11yBoxesLayer extends StatelessWidget {
  const _A11yBoxesLayer({
    super.key,
    required this.findings,
    required this.selectedIndex,
    required this.colors,
  });

  final List<(int, A11yFinding)> findings;
  final int? selectedIndex;
  final FannyColors colors;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _A11yBoxesPainter(
        findings: findings,
        selectedIndex: selectedIndex,
        colors: colors,
        toLocal: (global) {
          final box = context.findRenderObject();
          if (box is! RenderBox || !box.hasSize) return global;
          final topLeft = box.globalToLocal(global.topLeft);
          final bottomRight = box.globalToLocal(global.bottomRight);
          return Rect.fromPoints(topLeft, bottomRight);
        },
      ),
    );
  }
}

class _A11yBoxesPainter extends CustomPainter {
  _A11yBoxesPainter({
    required this.findings,
    required this.selectedIndex,
    required this.colors,
    required this.toLocal,
  });

  final List<(int, A11yFinding)> findings;
  final int? selectedIndex;
  final FannyColors colors;
  final Rect Function(Rect global) toLocal;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, finding) in findings) {
      final color = UiFlowA11yXrayOverlay.colorFor(finding.kind, colors);
      final selected = index == selectedIndex;
      final fill = Paint()
        ..color = color.withValues(alpha: selected ? 0.28 : 0.14)
        ..style = PaintingStyle.fill;
      final stroke = Paint()
        ..color = color.withValues(alpha: selected ? 1.0 : 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2.5 : 1.8;
      final rect = toLocal(finding.rect).inflate(selected ? 2 : 0);
      final rrect = RRect.fromRectAndRadius(
        rect,
        const Radius.circular(FannyPalette.radiusCompact),
      );
      canvas.drawRRect(rrect, fill);
      canvas.drawRRect(rrect, stroke);

      final badge = UiFlowA11yXrayOverlay.shortLabel(finding.kind);
      final tp = TextPainter(
        text: TextSpan(
          text: badge,
          style: TextStyle(
            color: colors.overlayForeground,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final maxLeft = size.width - tp.width - 8;
      final badgeTop = (rect.top - tp.height - 4).clamp(0.0, size.height);
      final badgeLeft = rect.left.clamp(
        0.0,
        maxLeft < 0 ? 0.0 : maxLeft,
      );
      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          badgeLeft,
          badgeTop,
          tp.width + 8,
          tp.height + 4,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        badgeRect,
        Paint()..color = color.withValues(alpha: 0.92),
      );
      tp.paint(canvas, Offset(badgeLeft + 4, badgeTop + 2));
    }
  }

  @override
  bool shouldRepaint(covariant _A11yBoxesPainter oldDelegate) {
    return oldDelegate.findings != findings ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.colors != colors;
  }
}

class _A11ySummaryPanel extends StatelessWidget {
  const _A11ySummaryPanel({
    super.key,
    required this.report,
    required this.visibleKinds,
    required this.visibleFindings,
    required this.selectedIndex,
    required this.onSelectFinding,
    required this.onToggleKind,
    required this.onRescan,
    required this.onExit,
  });

  final A11yAuditReport? report;
  final Set<A11yIssueKind> visibleKinds;
  final List<(int, A11yFinding)> visibleFindings;
  final int? selectedIndex;
  final ValueChanged<int> onSelectFinding;
  final ValueChanged<A11yIssueKind> onToggleKind;
  final VoidCallback onRescan;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final counts = report?.counts ??
        const {
          'touchTarget': 0,
          'missingLabel': 0,
          'lowContrast': 0,
        };
    final total = report?.findings.length ?? 0;
    final contrastNote = report != null && !report!.contrastChecked
        ? report!.contrastSkippedReason
        : null;

    return Material(
      color: colors.overlaySurface.withValues(alpha: 0.96),
      elevation: 8,
      borderRadius: BorderRadius.circular(FannyPalette.radius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.accessibility_new,
                    size: 16,
                    color: colors.overlayForeground,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      total == 0
                          ? 'A11y X-Ray · no issues'
                          : 'A11y X-Ray · $total issue'
                              '${total == 1 ? '' : 's'}',
                      style: FannyStyles.captionStrong.copyWith(
                        color: colors.overlayForeground,
                      ),
                    ),
                  ),
                  IconButton(
                    key: UiFlowA11yXrayOverlay.rescanKey,
                    tooltip: 'Rescan',
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: onRescan,
                    icon: Icon(
                      Icons.refresh,
                      size: 16,
                      color: colors.overlayForeground,
                    ),
                  ),
                  IconButton(
                    key: UiFlowA11yXrayOverlay.exitKey,
                    tooltip: 'Close X-Ray',
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: onExit,
                    icon: Icon(
                      Icons.close,
                      size: 16,
                      color: colors.overlayForeground,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final kind in A11yIssueKind.values)
                    _KindChip(
                      kind: kind,
                      count: counts[kind.name] ??
                          counts[_countKey(kind)] ??
                          0,
                      selected: visibleKinds.contains(kind),
                      onTap: () => onToggleKind(kind),
                    ),
                ],
              ),
            ),
            if (contrastNote != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Text(
                  contrastNote,
                  style: FannyStyles.caption.copyWith(
                    color: colors.overlayForeground.withValues(alpha: 0.72),
                    fontSize: 10,
                  ),
                ),
              ),
            if (visibleFindings.isNotEmpty)
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  itemCount: visibleFindings.length,
                  itemBuilder: (context, i) {
                    final (index, finding) = visibleFindings[i];
                    return _FindingTile(
                      finding: finding,
                      selected: index == selectedIndex,
                      onTap: () => onSelectFinding(index),
                    );
                  },
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Text(
                  total == 0
                      ? 'No accessibility issues on this screen. '
                          'Rescan after navigating.'
                      : 'All categories are hidden. Toggle a chip above.',
                  style: FannyStyles.caption.copyWith(
                    color: colors.overlayForeground.withValues(alpha: 0.78),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _countKey(A11yIssueKind kind) => switch (kind) {
    A11yIssueKind.touchTarget => 'touchTarget',
    A11yIssueKind.missingLabel => 'missingLabel',
    A11yIssueKind.lowContrast => 'lowContrast',
  };
}

class _KindChip extends StatelessWidget {
  const _KindChip({
    required this.kind,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final A11yIssueKind kind;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final accent = UiFlowA11yXrayOverlay.colorFor(kind, colors);
    final fg = colors.overlayForeground;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.28)
          : fg.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${UiFlowA11yXrayOverlay.shortLabel(kind)} $count',
                style: FannyStyles.caption.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FindingTile extends StatelessWidget {
  const _FindingTile({
    required this.finding,
    required this.selected,
    required this.onTap,
  });

  final A11yFinding finding;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    final accent = UiFlowA11yXrayOverlay.colorFor(finding.kind, colors);
    final fg = colors.overlayForeground;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.22)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 3),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      finding.message,
                      style: FannyStyles.caption.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (finding.summary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        finding.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FannyStyles.caption.copyWith(
                          color: fg.withValues(alpha: 0.7),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
