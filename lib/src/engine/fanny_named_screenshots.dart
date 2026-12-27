import 'package:flutter/foundation.dart';

/// One high-resolution PNG captured by a `ui.screenshot` step.
///
/// Lives in [FannyNamedScreenshots] for the current run only. It is not
/// attached to [StepResult], Time Machine, Cucumber, JSON, or JUnit.
final class FannyNamedScreenshot {
  const FannyNamedScreenshot({
    required this.name,
    required this.bytes,
    this.caption,
  });

  /// Identifier and default file stem (`name.png` when exporting).
  final String name;

  /// Optional label for manuals and demos.
  final String? caption;

  /// PNG bytes at the capture pixel ratio.
  final Uint8List bytes;

  /// Safe file name for [UiFlowConfig.exportRunFile] (`{slug}.png`).
  String get fileName => '${slugifyName(name)}.png';

  /// Turns [name] into a single path segment (no directories).
  static String slugifyName(String name) {
    final slug = name
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'-{2,}'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty || slug == '.' || slug == '..') {
      throw ArgumentError.value(
        name,
        'name',
        'must yield a non-empty file stem',
      );
    }
    return slug;
  }
}

/// Run-scoped store of [FannyNamedScreenshot]s from `ui.screenshot` steps.
///
/// Cleared when a new single-flow run starts, and when a HUD launch / Run All
/// session begins. During Run All, shots accumulate across flows until the
/// session ends. Survives View results so **Export → Screenshots** can hand
/// the PNGs to [UiFlowConfig.exportRunFile]. Hosts and tests read or clear
/// through this API; Fanny never writes them to disk itself.
abstract final class FannyNamedScreenshots {
  static final List<FannyNamedScreenshot> _items = <FannyNamedScreenshot>[];

  /// When true (Run All), [clearForNewFlow] is a no-op so shots accumulate.
  static bool retainAcrossFlows = false;

  /// Bumps when the store changes so Export menus can rebuild.
  static final ValueNotifier<int> generation = ValueNotifier<int>(0);

  /// Snapshots currently held for this run (insertion order).
  static List<FannyNamedScreenshot> get items =>
      List<FannyNamedScreenshot>.unmodifiable(_items);

  static bool get isEmpty => _items.isEmpty;

  static bool get isNotEmpty => _items.isNotEmpty;

  /// The shot last stored under [name], if any.
  static FannyNamedScreenshot? byName(String name) {
    for (var i = _items.length - 1; i >= 0; i--) {
      if (_items[i].name == name) return _items[i];
    }
    return null;
  }

  /// Drops every stored shot. Safe to call from tests and host code.
  static void clear() {
    if (_items.isEmpty) {
      retainAcrossFlows = false;
      return;
    }
    _items.clear();
    retainAcrossFlows = false;
    generation.value++;
  }

  /// Clears unless [retainAcrossFlows] is set for a Run All session.
  static void clearForNewFlow() {
    if (retainAcrossFlows) return;
    clear();
  }

  /// Starts a HUD session: empty store, optional batch retention.
  static void beginSession({required bool retainAcrossFlows}) {
    FannyNamedScreenshots.retainAcrossFlows = retainAcrossFlows;
    if (_items.isEmpty) {
      generation.value++;
      return;
    }
    _items.clear();
    generation.value++;
  }

  /// Replaces any prior shot with the same [shot.name], otherwise appends.
  static void put(FannyNamedScreenshot shot) {
    FannyNamedScreenshot.slugifyName(shot.name);
    final index = _items.indexWhere((item) => item.name == shot.name);
    if (index >= 0) {
      _items[index] = shot;
    } else {
      _items.add(shot);
    }
    generation.value++;
  }
}
