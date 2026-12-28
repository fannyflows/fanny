import 'package:flutter/widgets.dart';
import 'package:fanny/src/engine/ui_driver.dart';

/// Wraps host app content in a [RepaintBoundary] for release-safe frames.
///
/// Place this around the live app child that sits *under* Fanny HUD / ghost /
/// highlight [OverlayEntry]s so chrome is never painted into step PNGs.
/// Nested hosts are fine: the topmost mounted boundary wins.
///
/// In Flutter `--release` builds `RenderView.debugLayer` is null, so
/// debug-layer capture yields nothing. This boundary is what Time Machine,
/// `ui.screenshot`, failure frames, and step-by-step guide export use instead.
///
/// Pass [boundaryKey] when the host already owns a [GlobalKey] for the
/// boundary (for example to call `toImage` itself). Set [enabled] to `false`
/// to skip registration and render [child] unchanged.
class FannyCaptureHost extends StatefulWidget {
  const FannyCaptureHost({
    super.key,
    required this.child,
    this.boundaryKey,
    this.enabled = true,
  });

  /// Finder key for tests that assert the host is mounted.
  static const hostKey = ValueKey<String>('fannyCaptureHost');

  final Widget child;

  /// Optional host-owned key attached to the [RepaintBoundary].
  ///
  /// When null, Fanny creates an internal key. Provide one when the app
  /// already holds a [GlobalKey] it wants to share with capture.
  final GlobalKey? boundaryKey;

  /// When false, renders [child] without a capture boundary (debug / profile
  /// builds still fall back to `debugLayer` when available).
  final bool enabled;

  @override
  State<FannyCaptureHost> createState() => _FannyCaptureHostState();
}

class _FannyCaptureHostState extends State<FannyCaptureHost> {
  final GlobalKey _internalKey = GlobalKey(debugLabel: 'fannyCaptureBoundary');

  GlobalKey get _boundaryKey => widget.boundaryKey ?? _internalKey;

  @override
  void initState() {
    super.initState();
    _registerIfEnabled();
  }

  @override
  void didUpdateWidget(FannyCaptureHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.boundaryKey ?? _internalKey;
    final newKey = _boundaryKey;
    if (oldWidget.enabled) {
      if (!widget.enabled || oldKey != newKey) {
        UiDriver.unregisterCaptureBoundary(oldKey);
      }
    }
    _registerIfEnabled();
  }

  @override
  void dispose() {
    if (widget.enabled) {
      UiDriver.unregisterCaptureBoundary(_boundaryKey);
    }
    super.dispose();
  }

  void _registerIfEnabled() {
    if (!widget.enabled) return;
    UiDriver.registerCaptureBoundary(_boundaryKey);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return KeyedSubtree(key: FannyCaptureHost.hostKey, child: widget.child);
    }
    // Re-assert on every build so a host that stayed mounted under a pushed
    // route yields to the newer host, then becomes active again when it pops.
    UiDriver.registerCaptureBoundary(_boundaryKey);
    return RepaintBoundary(
      key: _boundaryKey,
      child: KeyedSubtree(key: FannyCaptureHost.hostKey, child: widget.child),
    );
  }
}
