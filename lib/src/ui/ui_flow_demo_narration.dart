import 'package:flutter/material.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/ui/fanny_palette.dart';

/// Lower-third subtitle shown during Demo pace.
///
/// Reads [UiFlowConfig.demoNarration]. Pointer-transparent so taps pass
/// through to the app under the demo.
class UiFlowDemoNarration extends StatelessWidget {
  const UiFlowDemoNarration({super.key});

  /// Finder key for the narration band in widget tests.
  static const bandKey = ValueKey<String>('uiFlowDemoNarration');

  @override
  Widget build(BuildContext context) {
    final colors = FannyPalette.of(context);
    return ValueListenableBuilder<String?>(
      valueListenable: UiFlowConfig.demoNarration,
      builder: (context, text, _) {
        if (text == null || text.isEmpty) {
          return const SizedBox.shrink();
        }
        final padding = MediaQuery.paddingOf(context);
        return IgnorePointer(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                0,
                24,
                padding.bottom + 28,
              ),
              child: KeyedSubtree(
                key: bandKey,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.ink.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(
                      FannyPalette.radiusCompact,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: FannyStyles.captionStrong.copyWith(
                        color: colors.paper,
                        fontSize: 15,
                        height: 1.35,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
