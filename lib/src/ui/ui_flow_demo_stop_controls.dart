import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fanny/src/engine/ui_driver.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/ui/fanny_palette.dart';

/// Start hint and Stop pill while Demo chrome is hidden.
///
/// Observes real user pointers without participating in hit testing, so
/// Demo driver taps still reach the app. Synthetic driver pointers are
/// ignored via [UiDriver.synthesizingPointers].
class UiFlowDemoStopControls extends StatefulWidget {
  const UiFlowDemoStopControls({
    super.key,
    required this.active,
    required this.onStop,
  });

  /// Finder key for the one-shot start hint.
  static const startHintKey = ValueKey<String>('uiFlowDemoStartHint');

  /// Finder key for the Stop demo pill.
  static const stopPillKey = ValueKey<String>('uiFlowDemoStopPill');

  /// True for the whole Demo session (running flow or batch gap).
  final bool active;

  final VoidCallback onStop;

  @override
  State<UiFlowDemoStopControls> createState() => _UiFlowDemoStopControlsState();
}

class _UiFlowDemoStopControlsState extends State<UiFlowDemoStopControls> {
  static const _hintVisibleFor = Duration(seconds: 3);
  static const _pillVisibleFor = Duration(milliseconds: 3500);
  static const _fadeFor = Duration(milliseconds: 220);

  bool _listening = false;
  bool _hintShownThisSession = false;
  bool _showHint = false;
  bool _showPill = false;
  Timer? _hintTimer;
  Timer? _pillTimer;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _onSessionStarted();
    }
  }

  @override
  void didUpdateWidget(covariant UiFlowDemoStopControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _onSessionStarted();
    } else if (!widget.active && oldWidget.active) {
      _onSessionEnded();
    }
  }

  @override
  void dispose() {
    _tearDownSession();
    super.dispose();
  }

  void _onSessionStarted() {
    _ensureListening();
    if (_hintShownThisSession) return;
    _hintShownThisSession = true;
    _hintTimer?.cancel();
    setState(() {
      _showHint = true;
      _showPill = false;
    });
    _hintTimer = Timer(_hintVisibleFor, () {
      if (!mounted || !_showHint) return;
      setState(() => _showHint = false);
    });
  }

  void _onSessionEnded() {
    _hintShownThisSession = false;
    _tearDownSession();
    if (_showHint || _showPill) {
      setState(() {
        _showHint = false;
        _showPill = false;
      });
    }
  }

  void _tearDownSession() {
    _hintTimer?.cancel();
    _hintTimer = null;
    _pillTimer?.cancel();
    _pillTimer = null;
    _stopListening();
  }

  void _ensureListening() {
    if (_listening) return;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
    _listening = true;
  }

  void _stopListening() {
    if (!_listening) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
    _listening = false;
  }

  void _onGlobalPointer(PointerEvent event) {
    if (!widget.active) return;
    if (event is! PointerDownEvent) return;
    if (UiDriver.synthesizingPointers) return;
    _revealStopPill();
  }

  void _revealStopPill() {
    _hintTimer?.cancel();
    _pillTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _showHint = false;
      _showPill = true;
    });
    _pillTimer = Timer(_pillVisibleFor, () {
      if (!mounted || !_showPill) return;
      setState(() => _showPill = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active && !_showHint && !_showPill) {
      return const SizedBox.shrink();
    }

    final colors = FannyPalette.of(context);
    final padding = MediaQuery.paddingOf(context);
    final strings = _DemoStopStrings.of(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_showHint)
          IgnorePointer(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, padding.top + 56, 24, 0),
                child: AnimatedOpacity(
                  opacity: _showHint ? 1 : 0,
                  duration: _fadeFor,
                  child: KeyedSubtree(
                    key: UiFlowDemoStopControls.startHintKey,
                    child: _DemoChromeChip(
                      colors: colors,
                      child: Text(
                        strings.tapToShowControls,
                        textAlign: TextAlign.center,
                        style: FannyStyles.captionStrong.copyWith(
                          color: colors.paper,
                          fontSize: 13,
                          height: 1.3,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_showPill)
          Positioned(
            top: padding.top + 12,
            right: padding.right + 12,
            child: MetaData(
              metaData: UiFlowConfig.hudHitTestToken,
              behavior: HitTestBehavior.opaque,
              child: AnimatedOpacity(
                opacity: _showPill ? 1 : 0,
                duration: _fadeFor,
                child: Semantics(
                  button: true,
                  label: strings.stopDemo,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: UiFlowDemoStopControls.stopPillKey,
                      onTap: widget.onStop,
                      borderRadius: BorderRadius.circular(
                        FannyPalette.radiusCompact,
                      ),
                      child: _DemoChromeChip(
                        colors: colors,
                        child: Text(
                          strings.stopDemo,
                          style: FannyStyles.captionStrong.copyWith(
                            color: colors.paper,
                            fontSize: 13,
                            height: 1.3,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DemoChromeChip extends StatelessWidget {
  const _DemoChromeChip({required this.colors, required this.child});

  final FannyColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.ink.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(FannyPalette.radiusCompact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: child,
      ),
    );
  }
}

@immutable
class _DemoStopStrings {
  const _DemoStopStrings({
    required this.tapToShowControls,
    required this.stopDemo,
  });

  final String tapToShowControls;
  final String stopDemo;

  static _DemoStopStrings of(BuildContext context) {
    final code =
        Localizations.maybeLocaleOf(context)?.languageCode ??
        PlatformDispatcher.instance.locale.languageCode;
    if (code == 'es') {
      return const _DemoStopStrings(
        tapToShowControls: 'Toca la pantalla para ver los controles',
        stopDemo: 'Detener demo',
      );
    }
    return const _DemoStopStrings(
      tapToShowControls: 'Tap the screen to show controls',
      stopDemo: 'Stop demo',
    );
  }
}
