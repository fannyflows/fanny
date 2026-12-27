import 'package:flutter/widgets.dart';
import 'package:fanny/src/engine/ui_driver.dart';

/// Wraps host app content in a [RepaintBoundary] for release-safe frames.
///
/// Place this around the live app child that sits *under* Fanny HUD / ghost /
/// highlight [OverlayEntry]s so chrome is never painted into step PNGs.
/// Nested hosts are fine: the topmost mounted boundary wins.
///
/// In Flutter `--release` builds `RenderView.debugLayer` is null, so
/// debug-layer capture yields nothing. This boundary is what Time Machine
/// and the Follow filmstrip use instead.
class FannyCaptureHost extends StatefulWidget {
  const FannyCaptureHost({super.key, required this.child});

  /// Finder key for tests that assert the host is mounted.
  static const hostKey = ValueKey<String>('fannyCaptureHost');

  final Widget child;

  @override
  State<FannyCaptureHost> createState() => _FannyCaptureHostState();
}

class _FannyCaptureHostState extends State<FannyCaptureHost> {
  final GlobalKey _boundaryKey = GlobalKey(debugLabel: 'fannyCaptureBoundary');

  @override
  void initState() {
    super.initState();
    UiDriver.registerCaptureBoundary(_boundaryKey);
  }

  @override
  void dispose() {
    UiDriver.unregisterCaptureBoundary(_boundaryKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Re-assert on every build so a host that stayed mounted under a pushed
    // route yields to the newer host, then becomes active again when it pops.
    UiDriver.registerCaptureBoundary(_boundaryKey);
    return RepaintBoundary(
      key: _boundaryKey,
      child: KeyedSubtree(
        key: FannyCaptureHost.hostKey,
        child: widget.child,
      ),
    );
  }
}
