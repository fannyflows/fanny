import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';

/// Kind of accessibility issue [A11yFinding] reports.
enum A11yIssueKind {
  /// Interactive control smaller than [A11yAuditOptions.minTargetSize].
  touchTarget,

  /// Interactive control (or image acting as one) with no usable name.
  missingLabel,

  /// Text whose foreground/background contrast fails WCAG AA.
  lowContrast,
}

/// One accessibility finding from [A11yAuditor.scan].
@immutable
final class A11yFinding {
  const A11yFinding({
    required this.kind,
    required this.rect,
    required this.message,
    this.summary = '',
    this.severity = 'error',
    this.metrics = const {},
  });

  final A11yIssueKind kind;
  final Rect rect;
  final String message;

  /// Short node label / description for HUD badges and reports.
  final String summary;

  /// `error` for gate failures; reserved for softer levels later.
  final String severity;

  /// Extra numbers (size, contrast ratio, thresholds).
  final Map<String, dynamic> metrics;

  String get kindLabel => switch (kind) {
    A11yIssueKind.touchTarget => 'touchTarget',
    A11yIssueKind.missingLabel => 'missingLabel',
    A11yIssueKind.lowContrast => 'lowContrast',
  };

  Map<String, dynamic> toJson() => {
    'kind': kindLabel,
    'message': message,
    'summary': summary,
    'severity': severity,
    'rect': {
      'left': _round(rect.left),
      'top': _round(rect.top),
      'width': _round(rect.width),
      'height': _round(rect.height),
    },
    if (metrics.isNotEmpty) 'metrics': metrics,
  };

  static double _round(double value) =>
      double.parse(value.toStringAsFixed(1));
}

/// Tunables for [A11yAuditor.scan] / `ui.auditA11y`.
@immutable
final class A11yAuditOptions {
  const A11yAuditOptions({
    this.minTargetSize = 48.0,
    this.checkContrast = true,
    this.normalContrastMin = 4.5,
    this.largeContrastMin = 3.0,
    this.checks,
  });

  /// Minimum width and height for interactive targets (logical px).
  final double minTargetSize;

  /// When false, skip pixel contrast even if a buffer is available.
  final bool checkContrast;

  /// WCAG AA ratio for normal text.
  final double normalContrastMin;

  /// WCAG AA ratio for large text (≥18px or bold ≥14px).
  final double largeContrastMin;

  /// Optional allow-list of [A11yIssueKind] names. Null = all checks.
  final Set<String>? checks;

  bool allows(A11yIssueKind kind) {
    final filter = checks;
    if (filter == null || filter.isEmpty) return true;
    return filter.contains(switch (kind) {
      A11yIssueKind.touchTarget => 'touchTarget',
      A11yIssueKind.missingLabel => 'missingLabel',
      A11yIssueKind.lowContrast => 'lowContrast',
    });
  }

  factory A11yAuditOptions.fromParams(Map<String, dynamic> params) {
    final rawChecks = params['checks'];
    Set<String>? checks;
    if (rawChecks is List) {
      checks = {
        for (final item in rawChecks)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      };
      if (checks.isEmpty) checks = null;
    }
    final minSize = _asDouble(params['minTargetSize']) ?? 48.0;
    return A11yAuditOptions(
      minTargetSize: minSize > 0 ? minSize : 48.0,
      checkContrast: params['checkContrast'] as bool? ?? true,
      checks: checks,
    );
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}

/// RGBA screenshot used for contrast sampling.
@immutable
final class A11yPixelBuffer {
  const A11yPixelBuffer({
    required this.width,
    required this.height,
    required this.bytes,
  });

  final int width;
  final int height;

  /// Length `width * height * 4`, row-major RGBA.
  final ByteData bytes;

  Color? pixelAt(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return null;
    final offset = (y * width + x) * 4;
    if (offset + 3 >= bytes.lengthInBytes) return null;
    return Color.fromARGB(
      bytes.getUint8(offset + 3),
      bytes.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
  }
}

/// Result of one accessibility scan.
@immutable
final class A11yAuditReport {
  const A11yAuditReport({
    required this.findings,
    required this.contrastChecked,
    this.contrastSkippedReason,
    this.minTargetSize = 48.0,
  });

  final List<A11yFinding> findings;
  final bool contrastChecked;
  final String? contrastSkippedReason;
  final double minTargetSize;

  Map<String, int> get counts {
    var touch = 0;
    var label = 0;
    var contrast = 0;
    for (final finding in findings) {
      switch (finding.kind) {
        case A11yIssueKind.touchTarget:
          touch++;
        case A11yIssueKind.missingLabel:
          label++;
        case A11yIssueKind.lowContrast:
          contrast++;
      }
    }
    return {
      'touchTarget': touch,
      'missingLabel': label,
      'lowContrast': contrast,
    };
  }

  Map<String, dynamic> toJson() => {
    'issueCount': findings.length,
    'issues': [for (final f in findings) f.toJson()],
    'counts': counts,
    'contrastChecked': contrastChecked,
    if (contrastSkippedReason != null)
      'contrastSkippedReason': contrastSkippedReason,
    'minTargetSize': minTargetSize,
  };
}

/// Live semantics + geometry accessibility audit.
///
/// Touch-target and missing-label checks use only the semantics tree and
/// [RenderBox] sizes — safe in profile and web release. Contrast needs an
/// optional [A11yPixelBuffer]; when missing, contrast is skipped cleanly.
final class A11yAuditor {
  A11yAuditor._();

  /// WCAG relative luminance for an sRGB [Color].
  static double relativeLuminance(Color color) {
    double linearize(double channel) {
      return channel <= 0.03928
          ? channel / 12.92
          : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
    }

    // Color.r/g/b are 0–1 floats on current Flutter.
    return 0.2126 * linearize(color.r) +
        0.7152 * linearize(color.g) +
        0.0722 * linearize(color.b);
  }

  /// WCAG contrast ratio between two colors (1–21).
  static double contrastRatio(Color a, Color b) {
    final l1 = relativeLuminance(a);
    final l2 = relativeLuminance(b);
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Resolve the live semantics root across pipeline owners / views.
  static SemanticsNode? findSemanticsRoot() {
    for (final view in RendererBinding.instance.renderViews) {
      final root = view.owner?.semanticsOwner?.rootSemanticsNode;
      if (root != null) return root;
    }
    SemanticsNode? found;
    void visit(PipelineOwner owner) {
      if (found != null) return;
      found = owner.semanticsOwner?.rootSemanticsNode;
      if (found != null) return;
      owner.visitChildren(visit);
    }

    visit(RendererBinding.instance.rootPipelineOwner);
    return found;
  }

  /// Scan the live tree. Ensures semantics are on for the duration.
  ///
  /// When calling from an async flow step, prefer enabling semantics and
  /// pumping a frame first (see [UiDriver.auditA11y]) so the tree is built.
  static A11yAuditReport scan({
    A11yAuditOptions options = const A11yAuditOptions(),
    A11yPixelBuffer? pixels,
    SemanticsNode? root,
    bool holdSemantics = true,
  }) {
    final ownedHandle =
        root == null && holdSemantics
        ? SemanticsBinding.instance.ensureSemantics()
        : null;
    try {
      final semanticsRoot = root ?? findSemanticsRoot();
      if (semanticsRoot == null) {
        return A11yAuditReport(
          findings: const [],
          contrastChecked: false,
          contrastSkippedReason: 'No semantics tree available',
          minTargetSize: options.minTargetSize,
        );
      }

      final findings = <A11yFinding>[];
      _visitSemantics(
        semanticsRoot,
        options: options,
        findings: findings,
      );

      var contrastChecked = false;
      String? contrastSkip;
      if (!options.allows(A11yIssueKind.lowContrast) ||
          !options.checkContrast) {
        contrastSkip = 'Contrast check disabled';
      } else if (pixels == null) {
        contrastSkip =
            'No pixel capture available (contrast skipped; '
            'touch targets and labels still checked)';
      } else {
        contrastChecked = true;
        _collectContrastFindings(
          options: options,
          pixels: pixels,
          findings: findings,
        );
      }

      return A11yAuditReport(
        findings: List.unmodifiable(findings),
        contrastChecked: contrastChecked,
        contrastSkippedReason: contrastSkip,
        minTargetSize: options.minTargetSize,
      );
    } finally {
      ownedHandle?.dispose();
    }
  }

  static void _visitSemantics(
    SemanticsNode node, {
    required A11yAuditOptions options,
    required List<A11yFinding> findings,
  }) {
    if (_isUnderFannyHud(node)) {
      // Entire Fanny HUD / X-Ray chrome — skip subtree.
      return;
    }

    final data = node.getSemanticsData();
    final rect = globalRectOf(node);
    final interactive = _isInteractive(data);
    final visibleRect =
        rect != null &&
            !rect.isEmpty &&
            rect.width >= 0.5 &&
            rect.height >= 0.5 &&
            _isOnScreen(rect)
        ? rect
        : null;

    if (interactive && visibleRect != null) {
      if (options.allows(A11yIssueKind.touchTarget)) {
        final min = options.minTargetSize;
        if (visibleRect.width < min || visibleRect.height < min) {
          findings.add(
            A11yFinding(
              kind: A11yIssueKind.touchTarget,
              rect: visibleRect,
              summary: _nodeSummary(data),
              message:
                  'Touch target '
                  '${visibleRect.width.toStringAsFixed(0)}×'
                  '${visibleRect.height.toStringAsFixed(0)} '
                  'is below ${min.toStringAsFixed(0)}×'
                  '${min.toStringAsFixed(0)}',
              metrics: {
                'width': _round(visibleRect.width),
                'height': _round(visibleRect.height),
                'minTargetSize': min,
              },
            ),
          );
        }
      }

      if (options.allows(A11yIssueKind.missingLabel)) {
        if (!_hasAccessibleName(node, data)) {
          findings.add(
            A11yFinding(
              kind: A11yIssueKind.missingLabel,
              rect: visibleRect,
              summary: _nodeSummary(data),
              message:
                  'Interactive control has no semantic label, '
                  'tooltip, or value',
            ),
          );
        }
      }
    }

    node.visitChildren((child) {
      _visitSemantics(
        child,
        options: options,
        findings: findings,
      );
      return true;
    });
  }

  static void _collectContrastFindings({
    required A11yAuditOptions options,
    required A11yPixelBuffer pixels,
    required List<A11yFinding> findings,
  }) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;

    void visitor(Element element) {
      if (_elementUnderFannyHud(element)) return;
      final renderObject = element.renderObject;
      if (renderObject is RenderParagraph) {
        _checkParagraphContrast(
          paragraph: renderObject,
          options: options,
          pixels: pixels,
          findings: findings,
        );
      }
      element.visitChildren(visitor);
    }

    visitor(root);
  }

  static void _checkParagraphContrast({
    required RenderParagraph paragraph,
    required A11yAuditOptions options,
    required A11yPixelBuffer pixels,
    required List<A11yFinding> findings,
  }) {
    if (!paragraph.hasSize || paragraph.size.isEmpty) return;
    if (_renderUnderFannyHud(paragraph)) return;

    final text = paragraph.text.toPlainText().trim();
    if (text.isEmpty) return;

    final style = paragraph.text.style;
    final fg = style?.color;
    if (fg == null || fg.a == 0) return;

    Offset topLeft;
    try {
      topLeft = paragraph.localToGlobal(Offset.zero);
    } catch (_) {
      return;
    }
    final rect = topLeft & paragraph.size;
    if (!_isOnScreen(rect)) return;

    final bg = _sampleBackground(pixels, rect);
    if (bg == null) return;

    final ratio = contrastRatio(fg, bg);
    final fontSize = style?.fontSize ?? 14.0;
    final weight = style?.fontWeight ?? FontWeight.w400;
    final isLarge =
        fontSize >= 18.0 ||
        (fontSize >= 14.0 && weight.value >= FontWeight.w700.value);
    final threshold =
        isLarge ? options.largeContrastMin : options.normalContrastMin;
    if (ratio + 0.001 >= threshold) return;

    findings.add(
      A11yFinding(
        kind: A11yIssueKind.lowContrast,
        rect: rect,
        summary: text.length > 40 ? '${text.substring(0, 37)}…' : text,
        message:
            'Contrast ${ratio.toStringAsFixed(2)}:1 is below '
            'WCAG AA ${threshold.toStringAsFixed(1)}:1'
            '${isLarge ? ' (large text)' : ''}',
        metrics: {
          'contrastRatio': double.parse(ratio.toStringAsFixed(2)),
          'threshold': threshold,
          'largeText': isLarge,
          'fontSize': fontSize,
        },
      ),
    );
  }

  static Color? _sampleBackground(A11yPixelBuffer pixels, Rect rect) {
    final samples = <Color>[];
    final points = <Offset>[
      Offset(rect.left - 2, rect.top - 2),
      Offset(rect.right + 2, rect.top - 2),
      Offset(rect.left - 2, rect.bottom + 2),
      Offset(rect.right + 2, rect.bottom + 2),
      Offset(rect.center.dx, rect.top - 3),
      Offset(rect.center.dx, rect.bottom + 3),
    ];
    for (final point in points) {
      final color = pixels.pixelAt(point.dx.round(), point.dy.round());
      if (color != null && color.a > 0.05) samples.add(color);
    }
    if (samples.isEmpty) {
      // Fall back to a pixel just inside the top edge (often background).
      final fallback = pixels.pixelAt(
        rect.center.dx.round().clamp(0, pixels.width - 1),
        rect.top.round().clamp(0, pixels.height - 1),
      );
      return fallback;
    }
    var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
    for (final c in samples) {
      r += c.r;
      g += c.g;
      b += c.b;
      a += c.a;
    }
    final n = samples.length.toDouble();
    return Color.from(
      alpha: a / n,
      red: r / n,
      green: g / n,
      blue: b / n,
    );
  }

  /// Global paint bounds for [node] in logical pixels, or null when empty.
  ///
  /// Semantics transforms include the device pixel ratio; hit testing and
  /// [RenderBox] geometry use logical pixels, so this divides by DPR.
  static Rect? globalRectOf(SemanticsNode node) {
    var matrix = Matrix4.identity();
    SemanticsNode? current = node;
    while (current != null) {
      final transform = current.transform;
      if (transform != null) {
        matrix = transform * matrix;
      }
      current = current.parent;
    }
    final physical = MatrixUtils.transformRect(matrix, node.rect);
    if (physical.isEmpty) return null;
    final views = ui.PlatformDispatcher.instance.views;
    final dpr = views.isEmpty ? 1.0 : views.first.devicePixelRatio;
    if (dpr == 1.0) return physical;
    return Rect.fromLTRB(
      physical.left / dpr,
      physical.top / dpr,
      physical.right / dpr,
      physical.bottom / dpr,
    );
  }

  static bool _isInteractive(SemanticsData data) {
    final flags = data.flagsCollection;
    return data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress) ||
        flags.isButton ||
        flags.isTextField ||
        flags.isToggled != ui.Tristate.none ||
        flags.isChecked != ui.CheckedState.none ||
        flags.isSlider ||
        flags.isLink;
  }

  static bool _hasAccessibleName(SemanticsNode node, SemanticsData data) {
    if (_nameFromData(data) != null) return true;
    var found = false;
    node.visitChildren((child) {
      if (found) return false;
      if (_hasAccessibleName(child, child.getSemanticsData())) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static String? _nameFromData(SemanticsData data) {
    final label = data.label.trim();
    if (label.isNotEmpty) return label;
    final tooltip = data.tooltip.trim();
    if (tooltip.isNotEmpty) return tooltip;
    final value = data.value.trim();
    if (value.isNotEmpty) return value;
    return null;
  }

  static String _nodeSummary(SemanticsData data) {
    final name = _nameFromData(data);
    if (name != null) {
      return name.length > 40 ? '${name.substring(0, 37)}…' : name;
    }
    final flags = data.flagsCollection;
    if (flags.isButton) return 'button';
    if (flags.isTextField) return 'text field';
    if (flags.isLink) return 'link';
    if (flags.isImage) return 'image';
    if (flags.isSlider) return 'slider';
    if (data.hasAction(SemanticsAction.tap)) return 'tappable';
    return 'control';
  }

  static bool _isOnScreen(Rect rect) {
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isEmpty) return true;
    final size = views.first.physicalSize / views.first.devicePixelRatio;
    final screen = Offset.zero & size;
    return screen.overlaps(rect);
  }

  static bool _isUnderFannyHud(SemanticsNode node) {
    final rect = globalRectOf(node);
    if (rect == null || rect.isEmpty) return false;
    final center = rect.center;
    final view = ui.PlatformDispatcher.instance.implicitView;
    final viewId = view?.viewId ?? 0;
    final hitResult = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hitResult, center, viewId);
    for (final entry in hitResult.path) {
      final target = entry.target;
      if (target is! RenderObject) continue;
      if (_renderUnderFannyHud(target)) return true;
      // First RenderObject in the path decides.
      return false;
    }
    return false;
  }

  static bool _renderUnderFannyHud(RenderObject target) {
    RenderObject? current = target;
    while (current != null) {
      if (current is RenderMetaData &&
          identical(current.metaData, UiFlowConfig.hudHitTestToken)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  static bool _elementUnderFannyHud(Element start) {
    Element? current = start;
    while (current != null) {
      final widget = current.widget;
      if (widget is MetaData &&
          identical(widget.metaData, UiFlowConfig.hudHitTestToken)) {
        return true;
      }
      Element? parent;
      current.visitAncestorElements((ancestor) {
        parent = ancestor;
        return false;
      });
      current = parent;
    }
    return false;
  }

  static double _round(double value) =>
      double.parse(value.toStringAsFixed(1));
}

/// Decode a PNG into an [A11yPixelBuffer], or null on failure.
Future<A11yPixelBuffer?> a11yPixelBufferFromPng(Uint8List png) async {
  try {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    final height = image.height;
    image.dispose();
    if (bytes == null) return null;
    return A11yPixelBuffer(width: width, height: height, bytes: bytes);
  } catch (_) {
    return null;
  }
}
