import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fanny/src/engine/a11y_auditor.dart';
import 'package:fanny/src/engine/fanny_named_screenshots.dart';
import 'package:fanny/src/engine/flow_token_resolver.dart';
import 'package:fanny/src/engine/selector_repair.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/engine/ui_text_resolver.dart';

/// Shows a live highlight for [rectGetter] and resolves after lead-in.
typedef UiHighlightCallback =
    Future<void> Function(Rect? Function() rectGetter);

/// Starts fade-out after the highlighted action (non-blocking).
typedef UiHighlightDismissCallback = void Function();

/// Paints a ghost-finger cue during Follow pace (non-blocking when possible).
typedef UiGhostCueCallback = Future<void> Function(UiGhostCue cue);

/// Kind of ghost-finger cue the live Follow overlay should paint.
enum UiGhostKind {
  /// Glide toward a target without a tap ripple yet.
  approach,

  /// Single expanding ripple.
  tap,

  /// Two ripples in sequence.
  doubleTap,

  /// Pulsing hold ring while a long-press runs.
  longPress,

  /// Soft tap cue over a text field.
  enterText,

  /// Finger slides along a path with a trail.
  drag,

  /// Same path treatment as [drag] for swipe gestures.
  swipe,

  /// Same path treatment as [drag] for scroll nudges.
  scroll,
}

/// One visual cue for the Follow-pace ghost finger overlay.
@immutable
class UiGhostCue {
  const UiGhostCue({
    required this.kind,
    this.targetRect,
    this.pathStart,
    this.pathEnd,
    this.hold,
  });

  /// Point cue that follows a live target rect.
  const UiGhostCue.point({
    required this.kind,
    required Rect? Function() this.targetRect,
    this.hold,
  }) : pathStart = null,
       pathEnd = null;

  /// Path cue for drag / swipe / scroll.
  const UiGhostCue.path({
    required this.kind,
    required Offset this.pathStart,
    required Offset this.pathEnd,
  }) : targetRect = null,
       hold = null;

  final UiGhostKind kind;

  /// Live global rect of the highlighted target, when known.
  final Rect? Function()? targetRect;

  /// Global start of a path gesture.
  final Offset? pathStart;

  /// Global end of a path gesture.
  final Offset? pathEnd;

  /// Hold duration for [UiGhostKind.longPress] pulse timing.
  final Duration? hold;

  bool get isPath {
    return kind == UiGhostKind.drag ||
        kind == UiGhostKind.swipe ||
        kind == UiGhostKind.scroll;
  }
}

/// Thrown when the user stops a UI flow during a wait loop.
class UiFlowStopped implements Exception {
  const UiFlowStopped();

  @override
  String toString() => 'Stopped by user';
}

/// A finder that timed out after finding no live elements.
class UiFinderNotFound extends TimeoutException {
  UiFinderNotFound({
    required this.params,
    required String message,
    required Duration duration,
  }) : super(message, duration);

  final Map<String, dynamic> params;
}

/// PNG + visible keys/texts captured when a UI step fails.
class UiFailContext {
  const UiFailContext({
    this.screenshot,
    this.beforeScreenshot,
    this.targetRect,
    this.matchCandidates = const [],
    this.visibleKeys = const [],
    this.visibleTexts = const [],
    this.screenLines = const [],
    this.selectorRepair,
  });

  final Uint8List? screenshot;
  final Uint8List? beforeScreenshot;
  final Map<String, double>? targetRect;
  final List<Map<String, dynamic>> matchCandidates;
  final List<String> visibleKeys;
  final List<String> visibleTexts;

  /// One finder-ready line per on-screen control ([screenOutlineLines]).
  final List<String> screenLines;
  final SelectorRepair? selectorRepair;
}

/// Framework asserts captured during a UI action (not swallowed by retries).
class UiFrameworkError implements Exception {
  const UiFrameworkError(this.messages);

  final List<String> messages;

  @override
  String toString() =>
      'Framework error during UI step: ${messages.join(' | ')}';
}

/// Optional host/test hook that replaces the built-in PNG capture path.
typedef FannyCapturePng =
    Future<Uint8List?> Function({required double pixelRatio});

/// Filmstrip frame after a successful UI step.
class UiStepSnapshot {
  const UiStepSnapshot({
    this.screenshot,
    this.beforeScreenshot,
    this.targetRect,
    this.matchCandidates = const [],
  });

  final Uint8List? screenshot;

  /// PNG captured just before the mutating gesture, when Follow pace kept one.
  final Uint8List? beforeScreenshot;
  final Map<String, double>? targetRect;
  final List<Map<String, dynamic>> matchCandidates;
}

/// Live wait target for the HUD (`Waiting · key=… · 8s`).
class UiWaitProgress {
  const UiWaitProgress({required this.target, required this.secondsLeft});

  final String target;
  final int secondsLeft;
}

enum _VisibilityReject { none, zeroSize, offscreen, covered, notHitTestable }

enum _HitOutcome { none, self, other }

enum _DragPlacement { threshold, before, center, after }

/// Drives the live Flutter widget tree from JSON `ui.*` flow steps.
///
/// Host apps register design-system hooks ([registerWidgetType],
/// [buttonTapResolver], [dropdownButtonTest], …) before running flows.
class UiDriver {
  UiDriver._();

  static const _maxVisibleKeys = 60;
  static const _maxScreenOutlineLines = 80;
  static const _maxVisibleTexts = 15;
  static const _maxMatchCandidates = 8;
  static const _maxFrameworkErrors = 3;
  static const _maxAncestorChain = 6;
  static const _maxScopeKeys = 8;
  static const _maxScopeTexts = 8;
  static const _filmstripPixelRatio = 0.4;

  /// Cap for frame capture. Mobile Safari can leave `toImage` pending forever;
  /// a timed null is better than a wedged Demo / Follow step.
  static const _captureTimeout = Duration(seconds: 3);

  /// Cap for a single frame wait. WebKit can leave `endOfFrame` pending when
  /// rAF stalls; settle / wait loops must re-check wall-clock deadlines.
  static const _frameWaitTimeout = Duration(milliseconds: 500);

  static UiHighlightCallback? onHighlight;

  /// Wired by the launcher to fade the ring after the action.
  static UiHighlightDismissCallback? onHighlightDone;

  /// Wired by the launcher for the Follow-pace ghost finger overlay.
  static UiGhostCueCallback? onGhostCue;

  /// Wired by the launcher to clear the ghost finger after the action.
  static VoidCallback? onGhostCueDone;

  /// Wired by the launcher to [FlowRunnerCubit.isStopRequested].
  static bool Function()? isStopRequested;

  /// Updated while a wait loop runs; cleared when the wait ends.
  static final ValueNotifier<UiWaitProgress?> waitProgress =
      ValueNotifier<UiWaitProgress?>(null);

  /// True while [pause] is holding the driver before the next action.
  static final ValueNotifier<bool> isPaused = ValueNotifier(false);

  /// When true, the live HUD ignores pointers so synthetic drags can hit
  /// the app under the expanded steps panel (bottom-right overlays Done).
  static final ValueNotifier<bool> passPointersThroughHud = ValueNotifier(
    false,
  );

  /// True while Fanny is dispatching a synthetic pointer into the tree.
  ///
  /// Demo stop controls use this so driver taps do not reveal the Stop pill.
  static bool synthesizingPointers = false;

  /// Optional direct tap for design-system buttons. Return null to use a pointer.
  static VoidCallback? Function(Element element)? buttonTapResolver;

  /// When set, `enabled: true` waits until this returns true.
  static bool Function(Element element)? enabledTest;

  /// Widget types counted as dialogs when deciding whether a tap opened one.
  static final dialogTypeNames = <String>{};

  /// Returns true when [widget] is a progress indicator that should block settle.
  static bool Function(Widget widget)? loaderTest;

  /// Maps an `icon` finder name to [IconData]. Unregistered names never match.
  static IconData? Function(String name)? iconResolver;

  /// Widgets treated as map pins. Their gesture wins, and they stay visible
  /// when the hit test lands on a parent viewer.
  static bool Function(Widget widget)? pinTest;

  /// Last value typed by [enterText]. A later text finder for the same
  /// string prefers matches outside that field (search results, not the bar).
  static String? _lastEnteredText;
  static Element? _lastEnteredField;

  /// Host dropdown button widgets (for example `DropdownButton2`).
  ///
  /// When null, Fanny never treats a widget as that button. Menu popups are
  /// still detected via [PopupRoute].
  static bool Function(Widget widget)? dropdownButtonTest;

  /// Widgets counted as interactive controls, on top of the built-in ones.
  ///
  /// Fanny knows the SDK's own controls by type: `InkWell`,
  /// `ButtonStyleButton`, `ListTile`, `Checkbox`, and the rest. A design
  /// system built on other classes is not one of those types — and neither is
  /// the same class from another package, which is how
  /// `package:material_ui` and `package:cupertino_ui` ship Material and
  /// Cupertino from Flutter 3.47 on. Name those widgets here.
  ///
  /// Affects the screen outline and what **Record** treats as tappable.
  /// Finders are unaffected: a step still matches by `key`, `text`, `label`,
  /// `identifier` or a [registerWidgetType] name.
  static bool Function(Widget widget)? controlTest;

  /// Routes counted as dialogs rather than as an open dropdown menu.
  ///
  /// `RawDialogRoute` — which `DialogRoute` extends in both the framework and
  /// `package:material_ui` — and `ModalBottomSheetRoute` are already
  /// excluded. Name a host route that is modal but is not a menu.
  static bool Function(Route<dynamic> route)? dialogRouteTest;

  static bool _isPin(Widget widget) => pinTest?.call(widget) ?? false;

  static bool _isDropdownButton(Widget widget) =>
      dropdownButtonTest?.call(widget) ?? false;

  static bool _isControl(Widget widget) => controlTest?.call(widget) ?? false;

  static bool _isDialogRoute(Route<dynamic> route) =>
      dialogRouteTest?.call(route) ?? false;

  /// Registered `type` finder names. Empty until the host calls
  /// [registerWidgetType].
  static final widgetTypes = <String, bool Function(Widget)>{};

  /// Registers a `type` finder name. Later registrations replace earlier ones.
  static void registerWidgetType(
    String name,
    bool Function(Widget widget) test,
  ) {
    widgetTypes[name] = test;
  }

  /// First mounted match for [params], or null.
  static Element? firstMatch(Map<String, dynamic> params) {
    final resolved = UiTextResolver.resolveParams(params);
    final matches = _findAll(resolved);
    return matches.isEmpty ? null : matches.first;
  }

  /// How many currently visible widgets match [params].
  ///
  /// Uses the same resolver as live steps ([UiTextResolver] + `_findAll`),
  /// then keeps only visible matches — the count the finder inspector shows.
  static int countVisibleMatches(Map<String, dynamic> params) {
    final resolved = UiTextResolver.resolveParams(params);
    return _findAll(resolved).where(_isVisible).length;
  }

  /// Called with the element a finder resolved to, before the action runs.
  ///
  /// The recorder uses it to describe a target while the tree still shows
  /// the screen the step was issued on.
  static void Function(Element element)? onTargetResolved;

  static void _notifyTarget(Element element) {
    final listener = onTargetResolved;
    if (listener == null) return;
    try {
      listener(element);
    } catch (_) {
      // Describing a target must never fail the action itself.
    }
  }

  /// On-stage matches for [params], resolved the way a live step resolves them.
  static List<Element> matchesOnStage(Map<String, dynamic> params) {
    final resolved = UiTextResolver.resolveParams(params);
    return _findAll(resolved).where(_isOnStage).toList();
  }

  /// Texts a `ui.readText` on [element] would collect.
  static List<String> textsOf(Element element) => _collectTexts(element);

  /// The editable a `ui.enterText` on [element] would type into.
  static EditableTextState? editableFor(Element element) =>
      _findEditable(element);

  /// Whether [element] passes the host's `enabled` test.
  static bool isActionablyEnabled(Element element) =>
      _isActionablyEnabled(element);

  /// True when a step on [element] depends on how its finder was written:
  /// dropdown menus and map pins take different paths for text and key.
  static bool finderShapeMatters(Element element) {
    if (_dropdownMenuIsOpen() || _isInsideDropdownMenu(element)) return true;
    if (_isDropdownButton(element.widget) ||
        _findDropdownAncestor(element) != null ||
        _findDropdownDescendant(element) != null) {
      return true;
    }
    return _isPin(element.widget) || _hasPinAncestor(element);
  }

  /// Registered `type` finder name for [widget], or null.
  static String? registeredTypeName(Widget widget) {
    return _registeredTypeName(widget);
  }

  /// Global paint rect of [element], or null when not laid out.
  static Rect? globalRectOf(Element element) => _globalRectOf(element);

  /// Texts under the first match, or empty when nothing matches.
  static List<String> textsUnder(Map<String, dynamic> params) {
    final match = firstMatch(params);
    if (match == null) return const [];
    return _collectTexts(match);
  }

  static Completer<void>? _pauseGate;
  static var _demoClearsPauseAttached = false;
  static Map<String, double>? _lastTargetRect;
  static List<Map<String, dynamic>> _lastMatchCandidates = const [];
  static Uint8List? _lastBeforeScreenshot;

  /// Host/test override for PNG capture. Tried before the capture boundary
  /// and `debugLayer` fallback so custom pipelines stay compatible.
  static FannyCapturePng? capturePngOverride;

  /// Stack of [RepaintBoundary] keys from [FannyCaptureHost]; topmost wins.
  static final List<GlobalKey> _captureBoundaryKeys = <GlobalKey>[];

  /// Registers a release-safe capture boundary (idempotent per key).
  static void registerCaptureBoundary(GlobalKey key) {
    _captureBoundaryKeys.remove(key);
    _captureBoundaryKeys.add(key);
  }

  /// Drops a capture boundary when its [FannyCaptureHost] unmounts.
  static void unregisterCaptureBoundary(GlobalKey key) {
    _captureBoundaryKeys.remove(key);
  }

  /// Clears capture-boundary registration (tests / host teardown).
  static void clearCaptureBoundaries() {
    _captureBoundaryKeys.clear();
  }

  /// Test-only: plant a before-frame as mutating actions would.
  @visibleForTesting
  static void debugPlantBeforeScreenshot(Uint8List? bytes) {
    _lastBeforeScreenshot = bytes;
  }

  /// Forgets what the last step found, before the next one looks.
  ///
  /// [_lastTargetRect], [_lastMatchCandidates] and [_lastBeforeScreenshot] are
  /// written by whichever action found something, and [captureFailContext]
  /// hands them to the `StepResult` as *this* step's evidence. A `ui.*` step
  /// that throws before it finds anything — a required param missing, a
  /// framework error, a finder the lint did not catch — used to report the
  /// **previous** step's ring, the previous step's candidates and the
  /// previous step's before-frame. The HUD drew it, the JSON report printed
  /// it and the Cucumber export attached it, all of it about the wrong step.
  ///
  /// The driver has no idea where one step ends, so the run loop says:
  /// `FlowRunnerCubit` calls this before every attempt at a `ui.*` action,
  /// and so does `ext.fanny.step`.
  static void beginStep() {
    _lastTargetRect = null;
    _lastMatchCandidates = const [];
    _lastBeforeScreenshot = null;
    waitProgress.value = null;
  }

  /// Forgets everything the last *run* left behind.
  ///
  /// [beginStep] plus the entered-field pair, which outlives a flow: it makes
  /// a match whose text equals what was last typed be dropped as "the field
  /// you just filled, not a result row". Across a Run All that is the field
  /// typed in flow 3 suppressing a legitimate match in flow 7, for as long as
  /// that field stays mounted.
  static void resetRunState() {
    beginStep();
    _lastEnteredText = null;
    _lastEnteredField = null;
  }

  static bool get _shouldStop => isStopRequested?.call() ?? false;

  static void _throwIfStopped() {
    if (_shouldStop) throw const UiFlowStopped();
  }

  /// Demo hides the pause control; a stuck gate would look like a freeze.
  ///
  /// Attaches once so Tools → Pace → Demo (and any other Demo assignment)
  /// clears a mid-run pause without the HUD resume button.
  static void ensureDemoClearsPause() {
    if (_demoClearsPauseAttached) return;
    _demoClearsPauseAttached = true;
    UiFlowConfig.pace.addListener(_onPaceClearsPause);
    if (UiFlowConfig.isDemo) resume();
  }

  static void _onPaceClearsPause() {
    if (UiFlowConfig.isDemo) resume();
  }

  /// Holds the next wait/tap until [resume] (HUD pause).
  ///
  /// No-op in Demo: the walkthrough must never wait on a manual resume.
  static void pause() {
    ensureDemoClearsPause();
    if (UiFlowConfig.isDemo) return;
    if (_pauseGate == null || _pauseGate!.isCompleted) {
      _pauseGate = Completer<void>();
    }
    isPaused.value = true;
  }

  static void resume() {
    final gate = _pauseGate;
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
    _pauseGate = null;
    isPaused.value = false;
  }

  static Future<void> _awaitIfPaused() async {
    ensureDemoClearsPause();
    while (_pauseGate != null && !_pauseGate!.isCompleted) {
      // Demo may flip on while a wait loop is already parked on the gate.
      if (UiFlowConfig.isDemo) {
        resume();
        return;
      }
      _throwIfStopped();
      await _pauseGate!.future;
    }
  }

  /// Awaits a frame without wedging if the engine stops painting.
  ///
  /// Plain `WidgetsBinding.endOfFrame` schedules rAF and can hang forever on
  /// Mobile Safari when the frame pipeline stalls. Demo overlays that used to
  /// schedule perpetual post-frame `setState` made that more likely — and any
  /// wait loop that only checks its wall-clock deadline *after* `endOfFrame`
  /// then never timed out either. This polls a short timer escape so settle /
  /// wait / tap paths can re-check deadlines.
  static Future<void> _awaitFrame({
    Duration timeout = _frameWaitTimeout,
  }) async {
    final binding = WidgetsBinding.instance;
    final done = Completer<void>();
    void complete() {
      if (!done.isCompleted) done.complete();
    }

    binding.scheduleFrameCallback((_) => complete());
    binding.addPostFrameCallback((_) => complete());
    binding.scheduleFrame();
    final giveUpAt = DateTime.now().add(timeout);
    while (!done.isCompleted) {
      if (DateTime.now().isAfter(giveUpAt)) return;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  static void _rememberMatch(
    Element? target, {
    List<Element> candidates = const [],
    Map<String, dynamic>? params,
  }) {
    _lastTargetRect = target == null ? null : _rectMapOf(target);
    if (candidates.isEmpty) {
      _lastMatchCandidates = const [];
      return;
    }
    final described = <Map<String, dynamic>>[];
    for (var i = 0; i < candidates.length && i < _maxMatchCandidates; i++) {
      described.add(_candidateMap(candidates[i], index: i, params: params));
    }
    _lastMatchCandidates = described;
  }

  static Map<String, double>? _rectMapOf(Element element) {
    final rect = _globalRectOf(element);
    if (rect == null) return null;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logical = view.physicalSize / view.devicePixelRatio;
    return {
      'left': rect.left,
      'top': rect.top,
      'width': rect.width,
      'height': rect.height,
      'screenWidth': logical.width,
      'screenHeight': logical.height,
    };
  }

  static Map<String, dynamic> _candidateMap(
    Element element, {
    required int index,
    Map<String, dynamic>? params,
  }) {
    final key = element.widget.key;
    final keyLabel = key is ValueKey ? key.value?.toString() : null;
    final texts = _collectTexts(element);
    final rect = _rectMapOf(element);
    final ancestors = _ancestorChain(element);
    return {
      'index': index,
      if (keyLabel != null && keyLabel.isNotEmpty) 'key': keyLabel,
      if (texts.isNotEmpty) 'text': texts.first,
      'type': element.widget.runtimeType.toString(),
      if (ancestors != null) 'ancestors': ancestors,
      if (rect != null) ...rect,
    };
  }

  static bool get _hasWidgetsBinding {
    try {
      WidgetsBinding.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Snapshot of the live frame and exists-level ValueKeys (UI failures).
  static Future<UiFailContext> captureFailContext({
    Map<String, dynamic>? finder,
    Map<String, dynamic>? originalParams,
    String? action,
  }) async {
    waitProgress.value = null;
    final hasTree = _hasWidgetsBinding;
    final keys = hasTree ? _collectVisibleKeys() : const <String>[];
    final texts = hasTree ? _collectVisibleTexts() : const <String>[];
    final evidence = hasTree
        ? _screenFailureEvidence(
            finder: finder,
            originalParams: originalParams,
            action: action,
          )
        : (lines: const <String>[], repair: null);
    final png =
        UiFlowConfig.captureFailureScreenshots &&
            (hasTree || capturePngOverride != null)
        ? await _capturePng()
        : null;
    final before = _lastBeforeScreenshot;
    _lastBeforeScreenshot = null;
    return UiFailContext(
      screenshot: png,
      beforeScreenshot: before,
      targetRect: _lastTargetRect,
      matchCandidates: List<Map<String, dynamic>>.from(_lastMatchCandidates),
      visibleKeys: keys,
      visibleTexts: texts,
      screenLines: evidence.lines,
      selectorRepair: evidence.repair,
    );
  }

  static ({List<String> lines, SelectorRepair? repair}) _screenFailureEvidence({
    Map<String, dynamic>? finder,
    Map<String, dynamic>? originalParams,
    String? action,
  }) {
    final literal = finder != null && originalParams != null
        ? _repairableField(finder, originalParams, action)
        : null;
    if (literal == null || finder == null) {
      return (lines: screenOutlineLines(), repair: null);
    }
    final type = finder['type'] as String?;
    final icon = finder['icon'] as String?;
    final candidates = <Map<String, dynamic>>[];
    final lines = _screenOutlineLines(
      onScreen: (element) {
        final widget = element.widget;
        final key = widget.key;
        final keyValue = key is ValueKey<String> && key.value.isNotEmpty
            ? key.value
            : null;
        final identifier = _semanticsIdentifierOf(widget);
        if ((keyValue == null && identifier == null) ||
            (type != null && !_matchesType(widget, type)) ||
            (icon != null && !_matchesIcon(widget, icon)) ||
            !_isOnStage(element) ||
            !_isVisible(element) ||
            (widget is ButtonStyleButton && !widget.enabled) ||
            (widget is IconButton && widget.onPressed == null)) {
          return;
        }
        final text = _outlineTextUnder(element);
        final label = _semanticsLabelOf(widget);
        candidates.add({
          if (keyValue != null) 'key': keyValue,
          if (text != null) 'text': text,
          if (label != null) 'label': label,
          if (identifier != null) 'identifier': identifier,
          if (type != null) 'sameType': true,
          if (icon != null) 'sameIcon': true,
        });
      },
    );
    final repair = SelectorRepair.suggest(
      finder: literal,
      previousValue: finder[literal] as String,
      candidates: candidates,
    );
    return (
      lines: lines,
      repair: repair != null && _matchesRepair(finder, repair) ? repair : null,
    );
  }

  static String? _repairableField(
    Map<String, dynamic> finder,
    Map<String, dynamic> original,
    String? action,
  ) {
    if (action != 'ui.tap' &&
        action != 'ui.readText' &&
        action != 'ui.waitFor') {
      return null;
    }
    const supportedParams = {
      'key',
      'text',
      'label',
      'identifier',
      'type',
      'icon',
      'timeoutSeconds',
      'exactText',
      'ignoreCase',
      'visible',
      'enabled',
      'unique',
    };
    if (finder.keys.any((key) => !supportedParams.contains(key))) return null;
    // Don't turn a post-interpolation value into a literal in the source.
    if (!mapEquals(finder, original) ||
        original.values.any(
          (value) =>
              value is String && FlowTokenResolver.pattern.hasMatch(value),
        )) {
      return null;
    }

    final selectors = ['key', 'text', 'label', 'identifier']
        .where(
          (key) => finder[key] is String && (finder[key] as String).isNotEmpty,
        )
        .toList();
    return selectors.length == 1 ? selectors.single : null;
  }

  static bool _matchesRepair(
    Map<String, dynamic> finder,
    SelectorRepair repair,
  ) {
    if (FlowTokenResolver.pattern.hasMatch(repair.replacement)) return false;
    var candidateRoots = _findAll({'key': repair.candidateKey});
    if (candidateRoots.isEmpty) {
      candidateRoots = _findAll({'identifier': repair.candidateKey});
    }
    final proposedMatches = _findAll({
      ...finder,
      repair.finder: repair.replacement,
    });
    if (candidateRoots.length != 1 || proposedMatches.length != 1) return false;
    final match = proposedMatches.single;
    if (!_isOnStage(match) ||
        !_isVisible(match) ||
        (finder['enabled'] == true && !_isActionablyEnabled(match)) ||
        (finder['text'] != null &&
            _dropdownMenuIsOpen() &&
            !_isInsideDropdownMenu(match))) {
      return false;
    }
    var matchBelongsToCandidate = identical(
      candidateRoots.single,
      proposedMatches.single,
    );
    if (!matchBelongsToCandidate) {
      _visitAncestors(proposedMatches.single, (ancestor) {
        if (identical(ancestor, candidateRoots.single)) {
          matchBelongsToCandidate = true;
          return false;
        }
        return true;
      });
    }
    return matchBelongsToCandidate;
  }

  /// Plain-text screen map for the AI prompt / clipboard (no coordinates).
  ///
  /// One line per on-screen control with a key, text, semantics label,
  /// identifier, or registered [widgetTypes] name. Empty screen → a single
  /// notice line.
  static String screenOutline() {
    final lines = screenOutlineLines();
    if (lines.isEmpty) {
      return 'No key, text, label, or identifier on screen';
    }
    return lines.join('\n');
  }

  /// Same rows as [screenOutline], without the empty-screen notice.
  static List<String> screenOutlineLines() => _screenOutlineLines();

  static List<String> _screenOutlineLines({void Function(Element)? onScreen}) {
    final lines = <String>[];
    var overflow = 0;
    void visitor(Element element) {
      if (_isFannyHudMeta(element.widget)) return;
      if (_isOnScreen(element)) {
        onScreen?.call(element);
        final line = _outlineLineFor(element);
        if (line != null) {
          if (lines.length >= _maxScreenOutlineLines) {
            overflow++;
          } else {
            lines.add(line);
          }
        }
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visitor(root);
    if (overflow > 0) {
      lines.add('… $overflow more');
    }
    return lines;
  }

  static String? _outlineLineFor(Element element) {
    final widget = element.widget;
    final key = widget.key;
    final keyLabel = key is ValueKey ? key.value?.toString() : null;
    final hasKey = keyLabel != null && keyLabel.isNotEmpty;
    final isPlainText = widget is Text || widget is RichText;
    if (isPlainText && !hasKey) return null;

    final typeName = _registeredTypeName(widget);
    final label = _semanticsLabelOf(widget);
    final identifier = _semanticsIdentifierOf(widget);
    final isShell = _isOutlineShell(widget);
    if (!hasKey &&
        !isShell &&
        label == null &&
        identifier == null &&
        typeName == null &&
        widget is! EditableText) {
      return null;
    }

    final text = _outlineTextUnder(element);
    if (!hasKey &&
        text == null &&
        label == null &&
        identifier == null &&
        typeName == null) {
      return null;
    }

    final bits = <String>[];
    if (hasKey) bits.add('key=$keyLabel');
    if (text != null) {
      bits.add('text="${_quoteOutline(text)}"');
    }
    if (label != null) {
      bits.add('label="${_quoteOutline(label)}"');
    }
    if (identifier != null) {
      bits.add('identifier="${_quoteOutline(identifier)}"');
    }
    if (typeName != null) bits.add('type=$typeName');
    return bits.join(' ');
  }

  static String? _registeredTypeName(Widget widget) {
    for (final entry in widgetTypes.entries) {
      if (entry.value(widget)) return entry.key;
    }
    return null;
  }

  static bool _isOutlineShell(Widget widget) {
    return widget is GestureDetector ||
        widget is InkWell ||
        widget is InkResponse ||
        widget is ButtonStyleButton ||
        widget is IconButton ||
        widget is FloatingActionButton ||
        widget is CupertinoButton ||
        widget is ListTile ||
        widget is Checkbox ||
        widget is Switch ||
        widget is SwitchListTile ||
        widget is CheckboxListTile ||
        widget is RadioListTile ||
        widget is DropdownButton ||
        widget is TextField ||
        widget is EditableText ||
        _isControl(widget);
  }

  /// First visible text under [root], skipping children that have a ValueKey.
  static String? _outlineTextUnder(Element root) {
    String? found;
    void visitor(Element element) {
      if (found != null) return;
      if (_isFannyHudMeta(element.widget)) return;
      if (!identical(element, root)) {
        final childKey = element.widget.key;
        if (childKey is ValueKey) {
          final value = childKey.value?.toString();
          if (value != null && value.isNotEmpty) return;
        }
      }
      final data = _textOf(element.widget)?.trim();
      if (data != null && data.isNotEmpty && _isOnScreen(element)) {
        found = data.length > 60 ? '${data.substring(0, 60)}…' : data;
        return;
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return found;
  }

  static String? _semanticsLabelOf(Widget widget) {
    if (widget is! Semantics) return null;
    final properties = widget.properties;
    final label = properties.label?.trim();
    if (label != null && label.isNotEmpty) return label;
    final tooltip = properties.tooltip?.trim();
    if (tooltip != null && tooltip.isNotEmpty) return tooltip;
    return null;
  }

  /// [Semantics.identifier] / [SemanticsProperties.identifier], trimmed.
  static String? _semanticsIdentifierOf(Widget widget) {
    if (widget is! Semantics) return null;
    final identifier = widget.properties.identifier?.trim();
    if (identifier == null || identifier.isEmpty) return null;
    return identifier;
  }

  static String _quoteOutline(String value) {
    return value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  }

  /// Optional before-frame for failure context only.
  ///
  /// Success Time Machine uses a single after-step capture ([captureStepSnapshot])
  /// so Follow/Fast never pay for before/after pairs that used to hang Safari.
  static Future<void> _captureBeforeFrame() async {
    _lastBeforeScreenshot = null;
  }

  /// Runs [action] while collecting [FlutterError] dumps (max 3).
  static Future<T> _withFrameworkErrorCapture<T>(
    Future<T> Function() action,
  ) async {
    final collected = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (collected.length < _maxFrameworkErrors) {
        collected.add(details.exceptionAsString().trim());
      }
      previous?.call(details);
    };
    try {
      final result = await action();
      if (collected.isNotEmpty) {
        throw UiFrameworkError(List<String>.unmodifiable(collected));
      }
      return result;
    } finally {
      FlutterError.onError = previous;
    }
  }

  /// One after-step PNG + last match rect for the success filmstrip.
  ///
  /// Timed via [_captureTimeout]: a null frame is better than a wedged run.
  /// Demo leaves [screenshot] null; Follow/Fast always attempt a capture.
  static Future<UiStepSnapshot> captureStepSnapshot() async {
    _lastBeforeScreenshot = null;
    if (!UiFlowConfig.captureSuccessScreenshots) {
      return UiStepSnapshot(
        targetRect: _lastTargetRect,
        matchCandidates: List<Map<String, dynamic>>.from(_lastMatchCandidates),
      );
    }
    final png = await _capturePng(pixelRatio: _filmstripPixelRatio);
    return UiStepSnapshot(
      screenshot: png,
      targetRect: _lastTargetRect,
      matchCandidates: List<Map<String, dynamic>>.from(_lastMatchCandidates),
    );
  }

  static Future<Map<String, dynamic>> tap(Map<String, dynamic> params) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      // A leftover DropdownRoute barrier covers siblings (e.g. Search).
      if (params['key'] != null && params['text'] == null) {
        await _ensureDropdownMenuClosed();
      }

      // Exist → scroll into view → prefer visible. Occlusion is checked in
      // _ensurePointerTarget (offscreen is scrolled, covers wait or fail).
      final existsWait = await _waitForElement(params, diagnoseMissing: true);
      var element = existsWait.element;
      if (!_isFullyOnScreen(element)) {
        await _ensureVisible(element, alignment: 0.0);
        await _settleUi();
        element = _resolveFresh(params, requireVisible: false) ?? element;
      }
      final visiblePool = _findAll(params).where(_isVisible).toList();
      if (visiblePool.isNotEmpty) {
        element =
            _pickMatch(visiblePool, _indexFrom(params)) ?? visiblePool.first;
      }
      // Do not wait on requireVisible here when covered: _ensurePointerTarget
      // recentres under pinned chrome and names the cover if it stays.
      _assertUniqueIfRequested(params, existsWait.matchedCount);
      await _highlight(element, params: params, ghostKind: UiGhostKind.tap);
      // Overlay rebuilds during lead-in can deactivate the old element.
      // Re-resolve before walking ancestors or the framework throws.
      element = await _resolveForAction(params, fallback: element);
      element = await _ensurePointerTarget(element, params);
      _rememberMatch(element, candidates: _findAll(params), params: params);

      try {
        final before = _uiSignature();
        final dialogsBefore = _dialogCount();
        final wasDropdown = _dropdownButtonTap(element) != null;
        final selectingText = params['text'] != null;
        final menuWasOpen = _dropdownMenuIsOpen();
        final tappedMenuItem = _isInsideDropdownMenu(element);
        var selectedMenuItem = tappedMenuItem;
        // Retry only when this tap could not hit the control. A clean miss
        // (radio, already-selected) must not fire a second pointer.
        final firstTapMissed = switch (_visibilityReject(element)) {
          _VisibilityReject.covered ||
          _VisibilityReject.offscreen ||
          _VisibilityReject.notHitTestable => true,
          _ => false,
        };

        await _captureBeforeFrame();
        // Menu items need a real pointer so the popup InkWell runs select +
        // Navigator.pop. Invoking a random ancestor GestureDetector can
        // "succeed" without closing the route.
        await _tapElement(element, useGestureCallback: !tappedMenuItem);
        await _settleUi();

        // Tapping the closed button label (same text as the item) only opens
        // the menu. Select the matching item once it is visible.
        if (selectingText &&
            !tappedMenuItem &&
            !menuWasOpen &&
            _dropdownMenuIsOpen()) {
          final itemWait = await _waitForElement(params, requireVisible: true);
          final item = await _ensurePointerTarget(itemWait.element, params);
          await _tapElement(item, useGestureCallback: false);
          await _settleUi();
          selectedMenuItem = true;
        }

        if (selectedMenuItem) {
          await _ensureDropdownMenuClosed();
        }

        final openedOverlay =
            selectedMenuItem ||
            wasDropdown ||
            _dropdownMenuIsOpen() ||
            _dialogCount() > dialogsBefore;

        if (UiFlowConfig.retryTapIfNoChange &&
            firstTapMissed &&
            !openedOverlay &&
            before == _uiSignature()) {
          final retry = _resolveFresh(params, requireVisible: true);
          if (retry != null) {
            await _tapElement(retry);
            await _settleUi();
          }
        }

        return {
          'status': 'ok',
          'action': 'tap',
          'matched': _describeMatch(params),
          'matchedCount': existsWait.matchedCount,
        };
      } finally {
        _finishHighlight();
        await _demoDwell();
      }
    });
  }

  /// Opens a dropdown by [key], selects the item matching [text], then closes.
  static Future<Map<String, dynamic>> selectOption(
    Map<String, dynamic> params,
  ) async {
    params = UiTextResolver.resolveParams(params);
    final key = params['key'] as String?;
    final text = params['text'] as String?;
    if (key == null || text == null) {
      throw ArgumentError('key and text are required for ui.selectOption');
    }

    await _ensureDropdownMenuClosed();

    if (!_dropdownMenuIsOpen()) {
      final openParams = <String, dynamic>{
        'key': key,
        'timeoutSeconds': params['timeoutSeconds'],
      };
      final openWait = await _waitForElement(openParams, requireVisible: true);
      await _highlight(openWait.element, params: openParams);
      try {
        await _tapElement(openWait.element);
        await _settleUi();
      } finally {
        _finishHighlight();
      }
    }

    final itemParams = <String, dynamic>{
      'text': text,
      if (params['ignoreCase'] != null) 'ignoreCase': params['ignoreCase'],
      'timeoutSeconds': params['timeoutSeconds'] ?? 10,
    };
    final itemWait = await _waitForElement(itemParams, requireVisible: true);
    await _highlight(itemWait.element, params: itemParams);
    try {
      await _tapElement(itemWait.element, useGestureCallback: false);
      await _settleUi();
      await _ensureDropdownMenuClosed();
    } finally {
      _finishHighlight();
    }

    return {
      'status': 'ok',
      'action': 'selectOption',
      'matched': _describeMatch(params),
      'matchedCount': itemWait.matchedCount,
    };
  }

  /// Waits for `dialogType` and taps `primaryType` or `secondaryType`.
  static Future<Map<String, dynamic>> confirmDialog(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      final button = (params['button'] as String? ?? 'primary').toLowerCase();
      final timeoutSeconds = params['timeoutSeconds'] ?? 15;

      final dialogType = params['dialogType'] as String?;
      final primaryType = params['primaryType'] as String?;
      final secondaryType = params['secondaryType'] as String?;
      if (dialogType == null || dialogType.isEmpty) {
        throw ArgumentError('dialogType is required for ui.confirmDialog');
      }
      if (primaryType == null || primaryType.isEmpty) {
        throw ArgumentError('primaryType is required for ui.confirmDialog');
      }

      await _waitForElement({
        'type': dialogType,
        'timeoutSeconds': timeoutSeconds,
      }, requireVisible: false);

      final isSecondary = button == 'secondary';
      final buttonType = isSecondary
          ? (secondaryType ?? primaryType)
          : primaryType;
      final tapParams = <String, dynamic>{
        'type': buttonType,
        'withinType': dialogType,
        'timeoutSeconds': timeoutSeconds,
      };
      final wait = await _waitForElement(tapParams, requireVisible: true);
      await _highlight(wait.element, params: tapParams);
      try {
        await _captureBeforeFrame();
        await _tapElement(wait.element);
        await _settleUi();
      } finally {
        _finishHighlight();
      }

      return {
        'status': 'ok',
        'action': 'confirmDialog',
        'button': button,
        'matched': _describeMatch(tapParams),
        'matchedCount': wait.matchedCount,
      };
    });
  }

  /// Hit-test visibility for the current frame. Widget tests use this because
  /// [probe] waits on [SchedulerBinding.endOfFrame], which never arrives
  /// unless a frame is already scheduled.
  @visibleForTesting
  static bool debugIsHitVisible(Map<String, dynamic> params) {
    return _findAll(params).any(_isVisible);
  }

  /// True when [finder] is (or is not) visible, respecting [timeoutSeconds].
  ///
  /// Used by step `when` gates and `repeat.whileVisible`. Timeout 0 checks
  /// the current frame only. Fractional seconds are honoured (e.g. `0.2`).
  static Future<bool> probe({
    required Map<String, dynamic> finder,
    required bool expectVisible,
    num timeoutSeconds = 0,
  }) async {
    var params = UiTextResolver.resolveParams(finder);
    params = {
      ...params,
      if (timeoutSeconds > 0) 'timeoutSeconds': timeoutSeconds,
    };
    await _awaitIfPaused();
    await _awaitFrame();

    if (timeoutSeconds <= 0) {
      final visible = _findAll(params).where(_isVisible).isNotEmpty;
      return expectVisible ? visible : !visible;
    }

    final timeout = Duration(milliseconds: (timeoutSeconds * 1000).round());
    final deadline = DateTime.now().add(timeout);
    while (true) {
      _throwIfStopped();
      await _awaitIfPaused();
      final visible = _findAll(params).where(_isVisible).isNotEmpty;
      if (expectVisible ? visible : !visible) return true;
      if (DateTime.now().isAfter(deadline)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await _awaitFrame();
    }
  }

  static Future<Map<String, dynamic>> waitFor(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final requireVisible = params['visible'] as bool? ?? false;
      final wait = await _waitForElement(
        params,
        requireVisible: requireVisible,
        diagnoseMissing: true,
      );
      return {
        'status': 'ok',
        'action': 'waitFor',
        'matched': _describeMatch(params),
        'matchedCount': wait.matchedCount,
      };
    });
  }

  /// Brief window before treating an absent match as already gone.
  ///
  /// After a tap that starts a route, the next step can race ahead of the
  /// new page's loader. Succeeding on the first empty poll then makes the
  /// following `waitFor` time out on a screen that never finished opening.
  static const _waitUntilGoneAppearGrace = Duration(milliseconds: 250);

  static Future<Map<String, dynamic>> waitUntilGone(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final timeout = _timeoutFrom(params);
      final deadline = DateTime.now().add(timeout);
      final appearDeadline = DateTime.now().add(_waitUntilGoneAppearGrace);
      var sawMatch = false;
      while (true) {
        _throwIfStopped();
        await _awaitIfPaused();
        if (!_isAbsent(params)) {
          sawMatch = true;
        } else if (sawMatch || DateTime.now().isAfter(appearDeadline)) {
          return {
            'status': 'ok',
            'action': 'waitUntilGone',
            'matched': _describeMatch(params),
          };
        }
        if (DateTime.now().isAfter(deadline)) {
          final leftover = _findAll(params).where(_isOnStage).toList();
          throw TimeoutException(
            'Timed out after ${_formatTimeoutSeconds(timeout)}s waiting for '
            '${_describeMatch(params)} to disappear'
            '${_formatRejected(leftover)}',
            timeout,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await _awaitFrame();
      }
    });
  }

  /// Fails unless [key] is drawn higher on screen than [thanKey].
  static Future<Map<String, dynamic>> assertAbove(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final key = params['key'] as String?;
      final thanKey = params['thanKey'] as String?;
      if (key == null || key.isEmpty) {
        throw ArgumentError('key is required for ui.assertAbove');
      }
      if (thanKey == null || thanKey.isEmpty) {
        throw ArgumentError('thanKey is required for ui.assertAbove');
      }
      if (key == thanKey) {
        throw ArgumentError('key and thanKey must differ for ui.assertAbove');
      }

      final timeoutSeconds = params['timeoutSeconds'] ?? 15;
      final upperParams = <String, dynamic>{
        'key': key,
        'timeoutSeconds': timeoutSeconds,
      };
      final lowerParams = <String, dynamic>{
        'key': thanKey,
        'timeoutSeconds': timeoutSeconds,
      };

      final upperWait = await _waitForElement(
        upperParams,
        requireVisible: false,
      );
      final lowerWait = await _waitForElement(
        lowerParams,
        requireVisible: false,
      );
      final upperElement = upperWait.element;
      final lowerElement = lowerWait.element;
      _rememberMatch(
        upperElement,
        candidates: [upperElement, lowerElement],
        params: upperParams,
      );

      final upperBox = upperElement.renderObject;
      final lowerBox = lowerElement.renderObject;
      if (upperBox is! RenderBox ||
          lowerBox is! RenderBox ||
          !upperBox.hasSize ||
          !lowerBox.hasSize) {
        throw StateError(
          'ui.assertAbove could not measure key=$key / thanKey=$thanKey',
        );
      }
      final upperY = upperBox.localToGlobal(Offset.zero).dy;
      final lowerY = lowerBox.localToGlobal(Offset.zero).dy;
      if (upperY >= lowerY) {
        throw StateError(
          'Expected key=$key above thanKey=$thanKey '
          '(y=$upperY is not above y=$lowerY)',
        );
      }
      return {
        'status': 'ok',
        'action': 'assertAbove',
        'key': key,
        'thanKey': thanKey,
        'upperY': upperY,
        'lowerY': lowerY,
      };
    });
  }

  static Future<Map<String, dynamic>> readText(
    Map<String, dynamic> rawParams,
  ) async {
    final params = UiTextResolver.resolveParams(rawParams);
    final wait = await _waitForElement(params, diagnoseMissing: true);
    final element = wait.element;
    await _highlight(element, params: params);
    try {
      final texts = _collectTexts(element);
      if (texts.isEmpty) {
        throw StateError('No text under ${_describeMatch(params)}');
      }
      final textIndex = _textIndexFrom(params);
      if (textIndex >= texts.length) {
        throw StateError(
          'textIndex $textIndex out of range '
          '(${texts.length} texts under ${_describeMatch(params)})',
        );
      }
      return {
        'status': 'ok',
        'action': 'readText',
        'matched': _describeMatch(params),
        'matchedCount': wait.matchedCount,
        'texts': texts,
        'text': texts[textIndex],
        // True when any label under the match looks like a clock value
        // (all-day placeholders are localized words without digits).
        'hasClockTime': texts.any((t) => RegExp(r'\d').hasMatch(t)),
      };
    } finally {
      _finishHighlight();
    }
  }

  static Future<Map<String, dynamic>> enterText(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      final text = params['text'] as String?;
      if (text == null) {
        throw ArgumentError('text is required for ui.enterText');
      }
      // `text` is the value to type, not a finder. Matching it would wait until
      // the field already shows that string. `l10n` is resolved after that
      // removal, so it can still name the field by translation key.
      final finderParams = UiTextResolver.resolveParams(
        Map<String, dynamic>.from(params)..remove('text'),
      );
      final wait = await _waitForElement(finderParams, requireVisible: true);
      var element = wait.element;
      await _ensureVisible(element);
      element = _resolveFresh(finderParams, requireVisible: true) ?? element;
      _assertUniqueIfRequested(finderParams, wait.matchedCount);
      await _highlight(
        element,
        params: finderParams,
        ghostKind: UiGhostKind.enterText,
      );
      element = await _resolveForAction(finderParams, fallback: element);
      element = await _ensurePointerTarget(element, finderParams);
      try {
        await _captureBeforeFrame();
        // Do not invoke ancestor GestureDetector.onTap here: describe/forms wrap
        // content in a dismiss-keyboard detector that would steal the tap.
        await _tapElement(element, useGestureCallback: false);
        await _awaitFrame();

        element = _resolveFresh(finderParams, requireVisible: true) ?? element;
        final state = _findEditable(element);
        if (state == null) {
          throw StateError('No EditableText under ${_describeMatch(params)}');
        }
        await _setEditableText(state, text);
        await _awaitFrame();
        await _settleUi();

        final actual = state.widget.controller.text;
        if (actual != text) {
          throw StateError(
            'enterText did not stick: expected "$text", got "$actual"',
          );
        }
        _lastEnteredText = text;
        _lastEnteredField = element;
        return {
          'status': 'ok',
          'action': 'enterText',
          'matched': _describeMatch(params),
          'matchedCount': wait.matchedCount,
          'text': text,
        };
      } finally {
        _finishHighlight();
        await _demoDwell();
      }
    });
  }

  /// Long-press then drag [fromKey] onto [toKey] (Home 4.0 tile reorder).
  ///
  /// Hold ~400 ms (above the 300 ms LongPressDraggable delay). Optional
  /// [placement]: `before`, `center`, or `after`. Omitted keeps the
  /// historical 70% drop so drag_anim's 55% swap threshold is crossed.
  static Future<Map<String, dynamic>> drag(Map<String, dynamic> params) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final fromKey = params['fromKey'] as String?;
      final toKey = params['toKey'] as String?;
      if (fromKey == null || fromKey.isEmpty) {
        throw ArgumentError('fromKey is required for ui.drag');
      }
      if (toKey == null || toKey.isEmpty) {
        throw ArgumentError('toKey is required for ui.drag');
      }
      if (fromKey == toKey) {
        throw ArgumentError('fromKey and toKey must differ for ui.drag');
      }

      final holdMs = (params['holdMs'] as num?)?.toInt() ?? 400;
      final settleMs = (params['settleMs'] as num?)?.toInt() ?? 200;
      final placement = _dragPlacementFrom(params['placement']);
      final timeoutSeconds = params['timeoutSeconds'] ?? 15;
      final fromParams = <String, dynamic>{
        'key': fromKey,
        'timeoutSeconds': timeoutSeconds,
        if (params['force'] != null) 'force': params['force'],
      };
      final toParams = <String, dynamic>{
        'key': toKey,
        'timeoutSeconds': timeoutSeconds,
        if (params['force'] != null) 'force': params['force'],
      };

      final fromWait = await _waitForElement(fromParams, requireVisible: false);
      var fromElement = fromWait.element;
      await _ensureVisible(fromElement);
      await _settleUi();
      fromElement =
          _resolveFresh(fromParams, requireVisible: true) ?? fromElement;
      fromElement = await _ensurePointerTarget(fromElement, fromParams);

      final toWait = await _waitForElement(toParams, requireVisible: false);
      var toElement = toWait.element;
      await _ensureVisible(toElement);
      await _settleUi();
      toElement = _resolveFresh(toParams, requireVisible: true) ?? toElement;
      toElement = await _ensurePointerTarget(toElement, toParams);

      _rememberMatch(
        fromElement,
        candidates: [fromElement, toElement],
        params: fromParams,
      );
      await _highlight(
        fromElement,
        params: fromParams,
        ghostKind: UiGhostKind.approach,
      );
      try {
        fromElement = await _resolveForAction(
          fromParams,
          fallback: fromElement,
        );
        toElement = _resolveFresh(toParams, requireVisible: true) ?? toElement;
        await _captureBeforeFrame();
        await _dragElementTo(
          fromElement,
          toElement,
          hold: Duration(milliseconds: holdMs),
          settle: Duration(milliseconds: settleMs),
          placement: placement,
        );
        await _settleUi();
        return {
          'status': 'ok',
          'action': 'drag',
          'fromKey': fromKey,
          'toKey': toKey,
          'placement': placement.name,
        };
      } finally {
        _finishHighlight();
        await _demoDwell();
      }
    });
  }

  static Future<Map<String, dynamic>> back(Map<String, dynamic> params) async {
    final nav = _findNavigatorState();
    if (nav == null || !nav.canPop()) {
      throw StateError('No Navigator that can pop');
    }
    nav.pop();
    await _awaitFrame();
    await _settleUi();
    return {'status': 'ok', 'action': 'back'};
  }

  /// High-resolution PNG for demos and manuals (`ui.screenshot`).
  ///
  /// Always captures, including Fast pace. Stores the result in
  /// [FannyNamedScreenshots] and never puts those bytes on [StepResult].
  /// Optional [params] `key` limits the frame to that widget; optional
  /// `pixelRatio` overrides the device pixel ratio; optional `caption`
  /// is kept with the shot for export.
  static Future<Map<String, dynamic>> screenshot(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final rawName = params['name'];
      if (rawName is! String || rawName.trim().isEmpty) {
        throw ArgumentError('name is required for ui.screenshot');
      }
      final name = rawName.trim();
      FannyNamedScreenshot.slugifyName(name);
      final caption = params['caption'] is String
          ? (params['caption'] as String).trim()
          : null;
      final pixelRatio = _pixelRatioFrom(params);
      final key = params['key'] is String ? params['key'] as String : null;

      Uint8List? png;
      if (key != null && key.isNotEmpty) {
        final wait = await _waitForElement(
          {'key': key},
          requireVisible: true,
          diagnoseMissing: true,
        );
        png = await _capturePngForElement(wait.element, pixelRatio: pixelRatio);
      } else {
        png = await _capturePng(pixelRatio: pixelRatio);
      }

      if (png == null || png.isEmpty) {
        throw StateError(
          'ui.screenshot could not capture a frame'
          '${key == null ? '' : ' for key=$key'}. '
          'Wrap app content in FannyCaptureHost for release builds.',
        );
      }

      FannyNamedScreenshots.put(
        FannyNamedScreenshot(
          name: name,
          bytes: png,
          caption: caption == null || caption.isEmpty ? null : caption,
        ),
      );

      return {
        'status': 'ok',
        'action': 'screenshot',
        'name': name,
        if (caption != null && caption.isNotEmpty) 'caption': caption,
        'bytes': png.length,
        'pixelRatio': pixelRatio,
        if (key != null && key.isNotEmpty) 'key': key,
      };
    });
  }

  /// Report layout overflows on the current screen. Does not crawl or tap.
  ///
  /// Settles a frame while capturing [FlutterError] dumps that mention a
  /// RenderFlex overflow. [failOnError] (default true) throws when any
  /// are found; set false to only return the list.
  static Future<Map<String, dynamic>> auditScreen(
    Map<String, dynamic> params,
  ) async {
    final failOnError = params['failOnError'] as bool? ?? true;
    final collected = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (collected.length < _maxFrameworkErrors) {
        collected.add(details.exceptionAsString().trim());
      }
      previous?.call(details);
    };
    try {
      await _awaitIfPaused();
      await _settleUi();
      // Overflows paint during layout; force one more frame.
      WidgetsBinding.instance.scheduleFrame();
      await _awaitFrame();
      await _settleUi();
    } finally {
      FlutterError.onError = previous;
    }

    final overflows = collected
        .where((message) {
          final lower = message.toLowerCase();
          return lower.contains('overflowed') ||
              lower.contains('renderflex overflow');
        })
        .toList(growable: false);

    if (failOnError && overflows.isNotEmpty) {
      throw StateError(
        'ui.auditScreen found ${overflows.length} overflow(s):\n'
        '${overflows.map((m) => '  - $m').join('\n')}',
      );
    }
    return {
      'status': 'ok',
      'action': 'auditScreen',
      'overflowCount': overflows.length,
      'overflows': overflows,
      'frameworkErrorCount': collected.length,
    };
  }

  /// Accessibility audit of the current screen (touch targets, labels,
  /// optional contrast).
  ///
  /// Walks the live [SemanticsNode] tree with geometry from visible
  /// [RenderBox]es. Contrast sampling needs a pixel capture; when none is
  /// available (typical web release), contrast is skipped and reported in
  /// the result without failing for that reason alone.
  ///
  /// [failOnError] (default true) throws when any issue is found — same
  /// convention as [auditScreen]. [failOnIssues] is accepted as an alias.
  static Future<Map<String, dynamic>> auditA11y(
    Map<String, dynamic> params,
  ) async {
    final failOnError =
        params['failOnError'] as bool? ??
        params['failOnIssues'] as bool? ??
        true;
    final options = A11yAuditOptions.fromParams(params);

    await _awaitIfPaused();
    await _settleUi();

    final semanticsHandle = SemanticsBinding.instance.ensureSemantics();
    try {
      _flushSemanticsNow();

      A11yPixelBuffer? pixels;
      String? captureNote;
      if (options.checkContrast && options.allows(A11yIssueKind.lowContrast)) {
        final rgba = await _captureRgba();
        if (rgba != null) {
          pixels = rgba;
        } else {
          captureNote =
              'No pixel capture available (contrast skipped; '
              'touch targets and labels still checked)';
        }
      }

      final report = A11yAuditor.scan(
        options: options,
        pixels: pixels,
        holdSemantics: false,
      );
      final payload = <String, dynamic>{
        'status': 'ok',
        'action': 'auditA11y',
        ...report.toJson(),
      };
      if (captureNote != null && report.contrastSkippedReason == null) {
        payload['contrastSkippedReason'] = captureNote;
        payload['contrastChecked'] = false;
      }

      if (failOnError && report.findings.isNotEmpty) {
        final lines = report.findings
            .map((f) => '  - [${f.kindLabel}] ${f.message}')
            .join('\n');
        throw StateError(
          'ui.auditA11y found ${report.findings.length} issue(s):\n$lines',
        );
      }
      return payload;
    } finally {
      semanticsHandle.dispose();
    }
  }

  /// Build the semantics tree immediately after [ensureSemantics].
  static void _flushSemanticsNow() {
    void visit(PipelineOwner owner) {
      owner.flushSemantics();
      owner.visitChildren(visit);
    }

    visit(RendererBinding.instance.rootPipelineOwner);
    for (final view in RendererBinding.instance.renderViews) {
      view.owner?.flushSemantics();
    }
  }

  /// Scroll a scrollable until [finder] is visible (lazy lists included).
  static Future<Map<String, dynamic>> scrollUntilVisible(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final direction = _scrollDirectionFrom(params['direction']);
      final timeout = _timeoutFrom(
        params['timeoutSeconds'] != null
            ? params
            : {...params, 'timeoutSeconds': 20},
      );
      final deadline = DateTime.now().add(timeout);
      final target = _describeMatch(params);

      while (true) {
        _throwIfStopped();
        await _awaitIfPaused();
        final exists = _findAll(params);
        final visible = exists.where(_isVisible).toList();
        if (visible.isNotEmpty) {
          final picked =
              _pickMatch(visible, _indexFrom(params)) ?? visible.first;
          _notifyTarget(picked);
          await _ensureVisible(picked);
          return {
            'status': 'ok',
            'action': 'scrollUntilVisible',
            'matched': target,
            'matchedCount': visible.length,
          };
        }
        if (exists.isNotEmpty) {
          final candidate =
              _pickMatch(exists, _indexFrom(params)) ?? exists.first;
          _notifyTarget(candidate);
          await _ensureVisible(candidate);
          await _settleUi();
          if (_findAll(params).where(_isVisible).isNotEmpty) {
            return {
              'status': 'ok',
              'action': 'scrollUntilVisible',
              'matched': target,
              'matchedCount': exists.length,
            };
          }
        }

        if (DateTime.now().isAfter(deadline)) {
          throw TimeoutException(
            'Timed out after ${timeout.inSeconds}s scrolling for $target',
            timeout,
          );
        }

        final moved = await _nudgeScrollable(
          params: params,
          direction: direction,
        );
        if (!moved) {
          final withinKey = params['withinKey'] as String?;
          if (withinKey != null) {
            final loose = _findAll(
              Map<String, dynamic>.from(params)..remove('withinKey'),
            );
            if (loose.isNotEmpty) {
              throw StateError(
                'scrollUntilVisible found $target outside '
                'withinKey=$withinKey (is the widget in another lane '
                'or was UI state not reset?)',
              );
            }
          }
          throw StateError(
            'scrollUntilVisible reached end of list looking for $target',
          );
        }
        await _settleUi();
      }
    });
  }

  static Future<Map<String, dynamic>> longPress(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final holdMs = (params['holdMs'] as num?)?.toInt() ?? 500;
      final wait = await _waitForElement(params, requireVisible: true);
      var element = wait.element;
      await _ensureVisible(element);
      element = _resolveFresh(params, requireVisible: true) ?? element;
      _assertUniqueIfRequested(params, wait.matchedCount);
      await _highlight(
        element,
        params: params,
        ghostKind: UiGhostKind.longPress,
        ghostHold: Duration(milliseconds: holdMs),
      );
      element = await _resolveForAction(params, fallback: element);
      element = await _ensurePointerTarget(element, params);
      try {
        await _captureBeforeFrame();
        await _pointerPress(element, hold: Duration(milliseconds: holdMs));
        await _settleUi();
        return {
          'status': 'ok',
          'action': 'longPress',
          'matched': _describeMatch(params),
          'matchedCount': wait.matchedCount,
        };
      } finally {
        _finishHighlight();
        await _demoDwell();
      }
    });
  }

  static Future<Map<String, dynamic>> doubleTap(
    Map<String, dynamic> params,
  ) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final wait = await _waitForElement(params, requireVisible: true);
      var element = wait.element;
      await _ensureVisible(element);
      element = _resolveFresh(params, requireVisible: true) ?? element;
      _assertUniqueIfRequested(params, wait.matchedCount);
      await _highlight(
        element,
        params: params,
        ghostKind: UiGhostKind.doubleTap,
      );
      element = await _resolveForAction(params, fallback: element);
      element = await _ensurePointerTarget(element, params);
      try {
        await _captureBeforeFrame();
        await _pointerTap(element);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        element = _resolveFresh(params, requireVisible: true) ?? element;
        element = await _ensurePointerTarget(element, params);
        await _pointerTap(element);
        await _settleUi();
        return {
          'status': 'ok',
          'action': 'doubleTap',
          'matched': _describeMatch(params),
          'matchedCount': wait.matchedCount,
        };
      } finally {
        _finishHighlight();
        await _demoDwell();
      }
    });
  }

  static Future<Map<String, dynamic>> swipe(Map<String, dynamic> params) async {
    return _withFrameworkErrorCapture(() async {
      params = UiTextResolver.resolveParams(params);
      await _awaitIfPaused();
      final direction = _scrollDirectionFrom(params['direction']);
      Offset start;
      final hasFinder =
          params['key'] != null ||
          params['text'] != null ||
          params['label'] != null ||
          params['identifier'] != null ||
          params['type'] != null ||
          params['icon'] != null;
      if (hasFinder) {
        final wait = await _waitForElement(params, requireVisible: true);
        var element = wait.element;
        await _ensureVisible(element);
        element = _resolveFresh(params, requireVisible: true) ?? element;
        await _highlight(
          element,
          params: params,
          ghostKind: UiGhostKind.approach,
        );
        try {
          element = await _resolveForAction(params, fallback: element);
          element = await _ensurePointerTarget(element, params);
          await _captureBeforeFrame();
          start = _unobstructedGlobalPoint(element) ?? _centerOf(element);
          final end = _swipeEnd(start, direction, element);
          await _pointerDrag(
            start: start,
            end: end,
            ghostKind: UiGhostKind.swipe,
          );
          await _settleUi();
          return {
            'status': 'ok',
            'action': 'swipe',
            'direction': direction.name,
            'matched': _describeMatch(params),
          };
        } finally {
          _finishHighlight();
        }
      }

      start = _viewportCenter();
      final end = _swipeEndFromViewport(start, direction);
      await _captureBeforeFrame();
      await _pointerDrag(start: start, end: end, ghostKind: UiGhostKind.swipe);
      await _settleUi();
      await _demoDwell();
      return {'status': 'ok', 'action': 'swipe', 'direction': direction.name};
    });
  }

  static Future<Map<String, dynamic>> hideKeyboard(
    Map<String, dynamic> params,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await _awaitFrame();
    await _settleUi();
    return {'status': 'ok', 'action': 'hideKeyboard'};
  }

  static Future<_WaitResult> _waitForElement(
    Map<String, dynamic> params, {
    bool requireVisible = false,
    bool diagnoseMissing = false,
  }) async {
    final timeout = _timeoutFrom(params);
    final deadline = DateTime.now().add(timeout);
    final target = _describeMatch(params);
    var misses = 0;
    var sawMatches = false;
    Element? lastExistsCandidate;
    try {
      while (true) {
        _throwIfStopped();
        await _awaitIfPaused();
        final secondsLeft = deadline.difference(DateTime.now()).inSeconds;
        waitProgress.value = UiWaitProgress(
          target: target,
          secondsLeft: secondsLeft < 0 ? 0 : secondsLeft,
        );
        final needEnabled = params['enabled'] == true;
        final existsMatches = _findAll(params);
        sawMatches = sawMatches || existsMatches.isNotEmpty;
        final index = _indexFrom(params);
        final inMenu = existsMatches.where(_isInsideDropdownMenu).toList();
        // The closed button paints the same label as the open menu.
        // Tapping that button again can assert in some dropdown packages.
        final waitForMenuItem = params['text'] != null && _dropdownMenuIsOpen();
        final existsPool = inMenu.isNotEmpty
            ? inMenu
            : (waitForMenuItem ? const <Element>[] : existsMatches);

        final visiblePool = existsPool.where(_isVisible).toList();
        final pool = requireVisible ? visiblePool : existsPool;
        // Prefer hit-testable matches in tree order when not requiring visible
        // strictly, so taps that share this wait get a better default.
        final preferred = requireVisible
            ? pool
            : (visiblePool.isNotEmpty ? visiblePool : existsPool);
        final picked = _pickMatch(preferred, index);
        if (picked != null) {
          if (!_isElementMounted(picked)) {
            // Frame raced; keep polling.
          } else if (needEnabled && !_isActionablyEnabled(picked)) {
            lastExistsCandidate = picked;
          } else {
            _rememberMatch(picked, candidates: preferred, params: params);
            _notifyTarget(picked);
            return _WaitResult(element: picked, matchedCount: preferred.length);
          }
        }
        if (existsPool.isNotEmpty) {
          lastExistsCandidate =
              _pickMatch(existsPool, index) ?? existsPool.first;
        }
        if (DateTime.now().isAfter(deadline)) {
          final rejected = existsPool.where((e) => !_isVisible(e)).toList();
          final message = _timeoutMessage(
            params: params,
            timeout: timeout,
            index: index,
            existsCount: existsPool.length,
            visibleCount: visiblePool.length,
            requireVisible: requireVisible,
            nearMiss: lastExistsCandidate,
            rejected: rejected,
            needEnabled: needEnabled,
          );
          if (diagnoseMissing && !sawMatches && !waitForMenuItem) {
            throw UiFinderNotFound(
              params: Map.unmodifiable(Map<String, dynamic>.from(params)),
              message: message,
              duration: timeout,
            );
          }
          throw TimeoutException(message, timeout);
        }
        misses++;
        // Scroll only the list that owns an exists-but-not-visible candidate.
        if (misses % 8 == 0 && lastExistsCandidate != null) {
          await _revealCandidate(lastExistsCandidate);
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await _awaitFrame();
      }
    } finally {
      waitProgress.value = null;
    }
  }

  static String _timeoutMessage({
    required Map<String, dynamic> params,
    required Duration timeout,
    required int index,
    required int existsCount,
    required int visibleCount,
    required bool requireVisible,
    Element? nearMiss,
    List<Element> rejected = const [],
    bool needEnabled = false,
  }) {
    final reason = nearMiss == null
        ? 'no match'
        : (needEnabled &&
              _isVisible(nearMiss) &&
              !_isActionablyEnabled(nearMiss))
        ? 'disabled'
        : _visibilityReject(nearMiss).name;
    final needed = needEnabled
        ? 'enabled'
        : (requireVisible ? 'visible' : 'exists');
    final winner = nearMiss == null ? null : _hitTestWinnerLabel(nearMiss);
    final winnerPart = winner == null ? '' : ', hitBy=$winner';
    final chain = nearMiss == null ? null : _ancestorChain(nearMiss);
    final chainPart = chain == null ? '' : ', ancestors=$chain';
    final scopePart = nearMiss == null && existsCount == 0
        ? _scopeMissPart(params)
        : '';
    final enteredPart = _enteredFieldTimeoutHint(params, existsCount);
    return 'Timed out after ${_formatTimeoutSeconds(timeout)}s waiting for '
        '${_describeMatch(params)} '
        '(exists=$existsCount, visible=$visibleCount, needed $needed '
        'index $index, nearMiss=$reason$winnerPart$chainPart)$scopePart'
        '$enteredPart'
        '${_formatRejected(rejected)}';
  }

  static String _formatTimeoutSeconds(Duration timeout) {
    final seconds = timeout.inMilliseconds / 1000;
    return seconds == seconds.roundToDouble()
        ? '${seconds.round()}'
        : '$seconds';
  }

  static String _enteredFieldTimeoutHint(
    Map<String, dynamic> params,
    int existsCount,
  ) {
    if (existsCount > 0) return '';
    final text = params['text'] as String?;
    final entered = _lastEnteredText;
    if (text == null || entered == null) return '';
    final ignoreCase = params['ignoreCase'] as bool? ?? false;
    final a = _normalizeVisibleText(text).trim();
    final b = _normalizeVisibleText(entered).trim();
    final same = ignoreCase ? a.toLowerCase() == b.toLowerCase() : a == b;
    if (!same) return '';
    return '. Only the enterText field still shows that text; '
        'no other match appeared (try type= for the result tile)';
  }

  /// When nothing matched inside a scope, list what the parent still holds.
  static String _scopeMissPart(Map<String, dynamic> params) {
    final withinKey = params['withinKey'] as String?;
    final withinType = params['withinType'] as String?;
    final hasKey = withinKey != null && withinKey.isNotEmpty;
    final hasType = withinType != null && withinType.isNotEmpty;
    if (!hasKey && !hasType) return '';

    final scopes = <Element>[];
    if (hasKey) {
      scopes.addAll(_findAll({'key': withinKey}));
    } else {
      scopes.addAll(_elementsOfType(withinType!, existsOnly: false));
    }
    if (scopes.isEmpty) {
      final label = hasKey ? 'withinKey=$withinKey' : 'withinType=$withinType';
      return ', scope missing ($label)';
    }

    final scope = scopes.first;
    final keys = _collectKeysUnder(scope, limit: _maxScopeKeys);
    final texts = _collectTextsUnder(scope, limit: _maxScopeTexts);
    final keyPart = keys.isEmpty ? 'none' : keys.join(',');
    final textPart = texts.isEmpty ? 'none' : texts.join(',');
    return ', scope=[keys=$keyPart; texts=$textPart]';
  }

  static List<String> _collectKeysUnder(Element root, {required int limit}) {
    final keys = <String>[];
    void visitor(Element element) {
      if (keys.length >= limit) return;
      if (_isFannyHudMeta(element.widget)) return;
      final widgetKey = element.widget.key;
      if (widgetKey is ValueKey) {
        final value = widgetKey.value?.toString();
        if (value != null && value.isNotEmpty) {
          keys.add(value);
        }
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return keys;
  }

  static List<String> _collectTextsUnder(Element root, {required int limit}) {
    final texts = <String>[];
    final seen = <String>{};
    void visitor(Element element) {
      if (texts.length >= limit) return;
      if (_isFannyHudMeta(element.widget)) return;
      final data = _textOf(element.widget)?.trim();
      if (data != null && data.isNotEmpty && seen.add(data)) {
        texts.add(data.length > 40 ? '${data.substring(0, 40)}…' : data);
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return texts;
  }

  /// Spot-style: name each rejected candidate and why it was skipped.
  static String _formatRejected(List<Element> rejected) {
    if (rejected.isEmpty) return '';
    final parts = <String>[];
    for (final element in rejected.take(5)) {
      final reason = _visibilityReject(element).name;
      final label =
          _shortTextUnder(element) ?? _widgetTypeLabel(element.widget);
      final winner = reason == 'covered' ? _hitTestWinnerLabel(element) : null;
      final chain = _ancestorChain(element);
      final base = winner == null
          ? '$label:$reason'
          : '$label:$reason(hitBy=$winner)';
      parts.add(chain == null ? base : '$base{$chain}');
    }
    final more = rejected.length > 5 ? ', +${rejected.length - 5} more' : '';
    return ', rejected=[${parts.join('; ')}$more]';
  }

  /// Short path of up to [_maxAncestorChain] parents: `Type#key > Type`.
  static String? _ancestorChain(Element element) {
    final parts = <String>[];
    _visitAncestors(element, (ancestor) {
      if (parts.length >= _maxAncestorChain) return false;
      final type = _widgetTypeLabel(ancestor.widget);
      if (type.startsWith('_')) return true;
      final key = ancestor.widget.key;
      final keyLabel = key is ValueKey ? key.value?.toString() : null;
      parts.add(
        keyLabel != null && keyLabel.isNotEmpty ? '$type#$keyLabel' : type,
      );
      return true;
    });
    if (parts.isEmpty) return null;
    return parts.reversed.join(' > ');
  }

  /// Prefer [registerWidgetType] names over minified [runtimeType] strings.
  static String _widgetTypeLabel(Widget widget) {
    for (final entry in widgetTypes.entries) {
      if (entry.value(widget)) return entry.key;
    }
    return widget.runtimeType.toString();
  }

  /// Widget that wins the hit-test at [element]'s center (when covered).
  static String? _hitTestWinnerLabel(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
    final global = box.localToGlobal(box.size.center(Offset.zero));
    final hitResult = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hitResult, global, _viewIdFor(box));
    // The HUD absorbed the point. Later entries are its ancestors
    // (SafeArea, Positioned, Overlay), not a widget sitting on the target.
    if (_frontMostIsFannyHud(hitResult)) return null;
    for (final entry in hitResult.path) {
      final target = entry.target;
      if (target is! RenderObject) continue;
      if (_renderIsUnderFannyHud(target)) continue;
      if (target == box || _isRenderDescendantOf(target, box)) continue;
      final label = _describeRenderHit(target);
      if (label != null) return label;
    }
    return null;
  }

  static String? _describeRenderHit(RenderObject target) {
    Element? host;
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return target.runtimeType.toString();
    void visitor(Element element) {
      if (host != null) return;
      if (element.renderObject == target) {
        host = element;
        return;
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    final element = host;
    if (element == null) return target.runtimeType.toString();

    final type = _widgetTypeLabel(element.widget);
    final text = _shortTextUnder(element);
    final key = element.widget.key;
    final keyPart = key is ValueKey ? ' key=${key.value}' : '';
    if (text != null && text.isNotEmpty) {
      return '$type("$text")$keyPart';
    }
    return '$type$keyPart';
  }

  static String? _shortTextUnder(Element element) {
    String? found;
    void visitor(Element current) {
      if (found != null) return;
      final data = _textOf(current.widget)?.trim();
      if (data != null && data.isNotEmpty) {
        found = data.length > 40 ? '${data.substring(0, 40)}…' : data;
        return;
      }
      current.visitChildren(visitor);
    }

    visitor(element);
    return found;
  }

  static int _dialogCount() {
    var count = 0;
    for (final name in dialogTypeNames) {
      count += _elementsOfType(name, existsOnly: false).length;
    }
    return count;
  }

  /// Scroll the ancestor of [candidate] so later rows can build. Page-sized
  /// scrollables (long lists) are included; never wraps to 0.
  static Future<void> _revealCandidate(Element candidate) async {
    if (!_isElementMounted(candidate)) return;
    if (_exists(candidate) && !_isOnScreen(candidate)) {
      await _ensureVisible(candidate);
      return;
    }
    ScrollableState? scrollable;
    candidate.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final box = ancestor.renderObject;
        if (box is RenderBox && box.hasSize && box.size.height > 0) {
          scrollable = ancestor.state as ScrollableState;
          return false;
        }
      }
      return true;
    });
    final state = scrollable;
    if (state == null) return;
    try {
      final position = state.position;
      if (!position.hasPixels || position.maxScrollExtent <= 0) return;
      final next = (position.pixels + position.viewportDimension * 0.8).clamp(
        0.0,
        position.maxScrollExtent,
      );
      if (next == position.pixels) return;
      position.jumpTo(next);
      await _awaitFrame();
    } catch (_) {
      // Scrollable not attached yet.
    }
  }

  static Element? _resolveFresh(
    Map<String, dynamic> params, {
    required bool requireVisible,
  }) {
    final existsMatches = _findAll(params);
    final inMenu = existsMatches.where(_isInsideDropdownMenu).toList();
    final waitForMenuItem = params['text'] != null && _dropdownMenuIsOpen();
    final existsPool = inMenu.isNotEmpty
        ? inMenu
        : (waitForMenuItem ? const <Element>[] : existsMatches);
    final visiblePool = existsPool.where(_isVisible).toList();
    final preferred = requireVisible
        ? visiblePool
        : (visiblePool.isNotEmpty ? visiblePool : existsPool);
    final picked = _pickMatch(preferred, _indexFrom(params));
    if (picked == null || !_isElementMounted(picked)) return null;
    return picked;
  }

  static void _assertUniqueIfRequested(
    Map<String, dynamic> params,
    int matchedCount,
  ) {
    if (params['unique'] != true) return;
    if (matchedCount <= 1) return;
    final matches = _findAll(params);
    _rememberMatch(
      matches.isEmpty ? null : matches.first,
      candidates: matches,
      params: params,
    );
    final details = _lastMatchCandidates
        .map((c) {
          final key = c['key'];
          final text = c['text'];
          final type = c['type'];
          final left = c['left'];
          final top = c['top'];
          final bits = <String>[
            if (key != null) 'key=$key',
            if (text != null) 'text=$text',
            if (type != null) 'type=$type',
            if (left != null && top != null) '@($left,$top)',
          ];
          return '  - ${bits.join(' ')}';
        })
        .join('\n');
    throw StateError(
      'Expected a unique match for ${_describeMatch(params)}, '
      'found $matchedCount\n$details',
    );
  }

  static List<Element> _findAll(
    Map<String, dynamic> params, {
    bool applyRelative = true,
  }) {
    final key = params['key'] as String?;
    final text = params['text'] as String?;
    final type = params['type'] as String?;
    final icon = params['icon'] as String?;
    final label = params['label'] as String?;
    final identifier = params['identifier'] as String?;
    final withinType = params['withinType'] as String?;
    final withinKey = params['withinKey'] as String?;
    final ignoreCase = params['ignoreCase'] as bool? ?? false;
    final exactText = params['exactText'] as bool? ?? false;
    final checked = params['checked'] as bool?;
    final selected = params['selected'] as bool?;
    final textRegex = _compileTextRegex(params['textRegex'], ignoreCase);

    Rect? belowOf;
    Rect? aboveOf;
    Rect? leftOf;
    Rect? rightOf;
    if (applyRelative) {
      belowOf = _relativeAnchorRect(params['below']);
      aboveOf = _relativeAnchorRect(params['above']);
      leftOf = _relativeAnchorRect(params['leftOf']);
      rightOf = _relativeAnchorRect(params['rightOf']);
    }

    final results = <Element>[];
    void visitor(Element element) {
      // Fanny HUD is test chrome only — never a flow target.
      if (_isFannyHudMeta(element.widget)) return;
      final widget = element.widget;
      // State and key/type name a container; text then matches inside it.
      final scoped =
          key != null || type != null || checked != null || selected != null;
      if (key != null && !_matchesKey(widget.key, key)) {
        element.visitChildren(visitor);
        return;
      }
      if (text != null) {
        // key/type containers match via nested text (e.g. list tiles).
        final textOk = scoped
            ? _matchesTextOrDescendant(
                element,
                text,
                ignoreCase: ignoreCase,
                exact: exactText,
              )
            : _matchesText(
                widget,
                text,
                ignoreCase: ignoreCase,
                exact: exactText,
              );
        if (!textOk) {
          element.visitChildren(visitor);
          return;
        }
      }
      if (label != null) {
        final labelOk = scoped
            ? _matchesSemanticsLabelOrDescendant(
                element,
                label,
                ignoreCase: ignoreCase,
                exact: exactText,
              )
            : _matchesSemanticsLabel(
                element,
                label,
                ignoreCase: ignoreCase,
                exact: exactText,
              );
        if (!labelOk) {
          element.visitChildren(visitor);
          return;
        }
      }
      if (identifier != null) {
        final identifierOk = scoped
            ? _matchesSemanticsIdentifierInScope(element, identifier)
            : _matchesSemanticsIdentifier(element, identifier);
        if (!identifierOk) {
          element.visitChildren(visitor);
          return;
        }
      }
      if (textRegex != null) {
        final regexOk = _matchesTextRegex(
          element,
          textRegex,
          descendants: scoped,
        );
        if (!regexOk) {
          element.visitChildren(visitor);
          return;
        }
      }
      if (checked != null &&
          _checkedState(element, descendants: key != null || type != null) !=
              checked) {
        element.visitChildren(visitor);
        return;
      }
      if (selected != null &&
          _selectedState(element, descendants: key != null || type != null) !=
              selected) {
        element.visitChildren(visitor);
        return;
      }
      if (type != null && !_matchesType(widget, type)) {
        element.visitChildren(visitor);
        return;
      }
      if (icon != null && !_matchesIcon(widget, icon)) {
        element.visitChildren(visitor);
        return;
      }
      if (key == null &&
          text == null &&
          type == null &&
          icon == null &&
          label == null &&
          identifier == null &&
          textRegex == null &&
          checked == null &&
          selected == null) {
        element.visitChildren(visitor);
        return;
      }
      if (withinType != null && !_hasAncestorType(element, withinType)) {
        element.visitChildren(visitor);
        return;
      }
      if (withinKey != null && !_hasAncestorKey(element, withinKey)) {
        element.visitChildren(visitor);
        return;
      }
      if (belowOf != null ||
          aboveOf != null ||
          leftOf != null ||
          rightOf != null) {
        final rect = _globalRectOf(element);
        if (rect == null) {
          element.visitChildren(visitor);
          return;
        }
        if (belowOf != null && rect.top < belowOf.bottom) {
          element.visitChildren(visitor);
          return;
        }
        if (aboveOf != null && rect.bottom > aboveOf.top) {
          element.visitChildren(visitor);
          return;
        }
        if (leftOf != null && rect.right > leftOf.left) {
          element.visitChildren(visitor);
          return;
        }
        if (rightOf != null && rect.left < rightOf.right) {
          element.visitChildren(visitor);
          return;
        }
      }
      // exists-level: non-empty render box. Visibility / enabled filtered later.
      if (_exists(element)) {
        results.add(element);
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) {
      visitor(root);
    }
    return _withoutLastEnteredField(
      results,
      text: text,
      ignoreCase: ignoreCase,
    );
  }

  /// After [enterText], the field paints the same string as a result row.
  /// Prefer the row; if only the field matches, surface a clear error.
  static List<Element> _withoutLastEnteredField(
    List<Element> matches, {
    required String? text,
    required bool ignoreCase,
  }) {
    if (matches.isEmpty || text == null || text.isEmpty) return matches;
    final entered = _lastEnteredText;
    if (entered == null || entered.isEmpty) return matches;
    final a = _normalizeVisibleText(text).trim();
    final b = _normalizeVisibleText(entered).trim();
    if (a.isEmpty || b.isEmpty) return matches;
    final same = ignoreCase ? a.toLowerCase() == b.toLowerCase() : a == b;
    if (!same) return matches;

    // Empty while only the field matches: waiters keep polling until a
    // result row appears. Tap then times out with a clear message.
    return matches
        .where((element) => !_isRelatedToLastEnteredField(element))
        .toList();
  }

  static bool _isRelatedToLastEnteredField(Element element) {
    final field = _lastEnteredField;
    if (field == null) return false;
    try {
      if (!field.mounted) return false;
    } catch (_) {
      return false;
    }
    if (identical(element, field)) return true;
    var underField = false;
    element.visitAncestorElements((ancestor) {
      if (identical(ancestor, field)) {
        underField = true;
        return false;
      }
      return true;
    });
    if (underField) return true;
    var wrapsField = false;
    field.visitAncestorElements((ancestor) {
      if (identical(ancestor, element)) {
        wrapsField = true;
        return false;
      }
      return true;
    });
    return wrapsField;
  }

  /// Compiles `textRegex`, or throws a step failure that names the pattern.
  static RegExp? _compileTextRegex(Object? raw, bool ignoreCase) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      return RegExp(raw, caseSensitive: !ignoreCase);
    } on FormatException catch (error) {
      throw StateError(
        'textRegex "$raw" is not a valid regular expression '
        '(${error.message})',
      );
    }
  }

  /// Resolves a nested `below` / `above` / `leftOf` / `rightOf` finder to
  /// its first match rect.
  static Rect? _relativeAnchorRect(Object? raw) {
    if (raw is! Map) return null;
    final anchors = _findAll(
      Map<String, dynamic>.from(raw),
      applyRelative: false,
    );
    if (anchors.isEmpty) return null;
    return _globalRectOf(anchors.first);
  }

  static double _pixelRatioFrom(Map<String, dynamic> params) {
    final raw = params['pixelRatio'];
    if (raw is num && raw > 0) return raw.toDouble();
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return 2.0;
    final dpr = views.first.devicePixelRatio;
    return dpr > 0 ? dpr : 2.0;
  }

  static Future<Uint8List?> _capturePng({double pixelRatio = 1.0}) async {
    try {
      return await _capturePngUncapped(
        pixelRatio: pixelRatio,
      ).timeout(_captureTimeout, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _capturePngUncapped({
    required double pixelRatio,
  }) async {
    final override = capturePngOverride;
    if (override != null) {
      return override(pixelRatio: pixelRatio);
    }
    final image = await _captureUiImage(pixelRatio: pixelRatio);
    if (image == null) return null;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes?.buffer.asUint8List();
  }

  /// PNG of [element]'s paint bounds inside the nearest repaint boundary.
  ///
  /// Uses [RenderObject.debugLayer] to clip when present (debug / profile).
  /// In release, falls back to the nearest [RenderRepaintBoundary.toImage]
  /// or a full-frame capture — still high resolution, possibly wider than
  /// the widget when no layer is retained.
  static Future<Uint8List?> _capturePngForElement(
    Element element, {
    required double pixelRatio,
  }) async {
    try {
      return await _capturePngForElementUncapped(
        element,
        pixelRatio: pixelRatio,
      ).timeout(_captureTimeout, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _capturePngForElementUncapped(
    Element element, {
    required double pixelRatio,
  }) async {
    final override = capturePngOverride;
    if (override != null) {
      return override(pixelRatio: pixelRatio);
    }
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize) return null;

    RenderObject boundary = box;
    while (!boundary.isRepaintBoundary) {
      final parent = boundary.parent;
      if (parent == null) break;
      boundary = parent;
    }

    final reference = _offsetLayerOf(boundary) != null
        ? boundary
        : _activeCaptureBoundary();
    final layer = _offsetLayerOf(reference);
    if (layer != null && reference is RenderBox) {
      final transform = box.getTransformTo(reference);
      final bounds = MatrixUtils.transformRect(
        transform,
        Offset.zero & box.size,
      );
      if (!bounds.isEmpty) {
        final image = await layer.toImage(bounds, pixelRatio: pixelRatio);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return bytes?.buffer.asUint8List();
      }
    }

    if (boundary is RenderRepaintBoundary) {
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes?.buffer.asUint8List();
    }

    return _capturePngUncapped(pixelRatio: pixelRatio);
  }

  static OffsetLayer? _offsetLayerOf(RenderObject? object) {
    if (object == null) return null;
    final debug = object.debugLayer;
    if (debug is OffsetLayer) return debug;
    return null;
  }

  /// Raw RGBA capture for a11y contrast.
  ///
  /// Prefers a [FannyCaptureHost] boundary (release-safe); falls back to
  /// [RenderView.debugLayer] when no host is registered.
  static Future<A11yPixelBuffer?> _captureRgba({
    double pixelRatio = 1.0,
  }) async {
    try {
      final image = await _captureUiImage(
        pixelRatio: pixelRatio,
      ).timeout(_captureTimeout, onTimeout: () => null);
      if (image == null) return null;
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

  /// Resolves the topmost usable [RenderRepaintBoundary] from hosts.
  ///
  /// Skips keys that are unmounted, detached, or have zero layout size so
  /// capture can fall through to an older host or `debugLayer`.
  static RenderRepaintBoundary? _activeCaptureBoundary() {
    for (var i = _captureBoundaryKeys.length - 1; i >= 0; i--) {
      final context = _captureBoundaryKeys[i].currentContext;
      if (context == null || !context.mounted) continue;
      final renderObject = context.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) continue;
      if (!renderObject.attached) continue;
      if (!_boundaryHasUsableSize(renderObject)) continue;
      return renderObject;
    }
    return null;
  }

  static bool _boundaryHasUsableSize(RenderRepaintBoundary boundary) {
    if (!boundary.hasSize) return false;
    final size = boundary.size;
    return size.width > 0 && size.height > 0;
  }

  /// Release-safe frame source: [FannyCaptureHost] boundary, then debugLayer.
  ///
  /// `RenderView.debugLayer` is null in Flutter `--release` (including the
  /// GitHub Pages web demo), so hosts wrap app content in [FannyCaptureHost].
  /// Unmounted / zero-size boundaries and unsupported-renderer failures return
  /// null instead of throwing.
  static Future<ui.Image?> _captureUiImage({double pixelRatio = 1.0}) async {
    final boundary = _activeCaptureBoundary();
    if (boundary != null) {
      try {
        return await boundary.toImage(pixelRatio: pixelRatio);
      } catch (_) {
        // Not painted yet, or the renderer cannot snapshot this boundary.
      }
    }
    try {
      final views = RendererBinding.instance.renderViews;
      if (views.isEmpty) return null;
      final renderView = views.first;
      final layer = renderView.debugLayer;
      if (layer is! OffsetLayer) return null;
      final bounds = renderView.paintBounds;
      if (bounds.isEmpty) return null;
      return await layer.toImage(bounds, pixelRatio: pixelRatio);
    } catch (_) {
      return null;
    }
  }

  static List<String> _collectVisibleKeys() {
    final keys = <String>[];
    void visitor(Element element) {
      if (keys.length >= _maxVisibleKeys) return;
      if (_isFannyHudMeta(element.widget)) return;
      final widgetKey = element.widget.key;
      if (widgetKey is ValueKey && _exists(element)) {
        final value = widgetKey.value?.toString();
        if (value != null && value.isNotEmpty) {
          keys.add(value);
        }
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visitor(root);
    return keys;
  }

  static List<String> _collectVisibleTexts() {
    final texts = <String>[];
    final seen = <String>{};
    void visitor(Element element) {
      if (texts.length >= _maxVisibleTexts) return;
      if (_isFannyHudMeta(element.widget)) return;
      final data = _textOf(element.widget)?.trim();
      if (data != null &&
          data.isNotEmpty &&
          _isOnScreen(element) &&
          seen.add(data)) {
        texts.add(data.length > 60 ? '${data.substring(0, 60)}…' : data);
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visitor(root);
    return texts;
  }

  static Element? _pickMatch(List<Element> matches, int index) {
    if (matches.isEmpty) return null;
    if (index == -1) return matches.last;
    if (index >= 0 && index < matches.length) return matches[index];
    return null;
  }

  /// Index of [hint] among visible matches for [params].
  ///
  /// Null when there is at most one match (no `index` in recorded JSON).
  /// When several match, always returns an index (0 when [hint] is first).
  static int? indexAmongVisibleMatches(
    Map<String, dynamic> params,
    Element hint,
  ) {
    final matches = _findAll(params).where(_isVisible).toList();
    if (matches.length <= 1) return null;
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      if (identical(match, hint)) return i;
      if (_elementContains(match, hint) || _elementContains(hint, match)) {
        return i;
      }
    }
    return 0;
  }

  static bool _elementContains(Element ancestor, Element descendant) {
    var found = false;
    void visitor(Element element) {
      if (found) return;
      if (identical(element, descendant)) {
        found = true;
        return;
      }
      element.visitChildren(visitor);
    }

    ancestor.visitChildren(visitor);
    return found;
  }

  static bool _matchesIcon(Widget widget, String iconName) {
    if (widget is! Icon) return false;
    final expected = _iconDataForName(iconName);
    if (expected == null) return false;
    final actual = widget.icon;
    if (actual == null) return false;
    // Prefer IconData.== (codePoint + family + package), then codePoint-only
    // so map markers still match across package import paths.
    return actual == expected || actual.codePoint == expected.codePoint;
  }

  static IconData? _iconDataForName(String iconName) =>
      iconResolver?.call(iconName);

  static bool _isAbsent(Map<String, dynamic> params) {
    // Offstage / covered-route matches (e.g. previous page form text) do
    // not count. Built rows below the fold still do: they are on-stage.
    final matches = _findAll(params).where(_isOnStage).toList();
    if (matches.isEmpty) return true;

    final scopeType = params['scopeType'] as String?;
    if (scopeType != null && params['ignoreWhileLoading'] == true) {
      final scopes = _elementsOfType(scopeType, existsOnly: false);
      // Still refreshing: do not treat leftover matches as final.
      if (scopes.any(_containsLoader)) return false;
    }
    return false;
  }

  /// On-stage: exists and not under an [Offstage] ancestor. Inactive routes
  /// wrap their subtree in Offstage; offscreen list rows do not.
  static bool _isOnStage(Element element) {
    if (!_exists(element)) return false;
    var offstage = false;
    _visitAncestors(element, (ancestor) {
      final widget = ancestor.widget;
      if (widget is Offstage && widget.offstage) {
        offstage = true;
        return false;
      }
      return true;
    });
    return !offstage;
  }

  static List<Element> _elementsOfType(
    String typeName, {
    bool existsOnly = true,
  }) {
    final results = <Element>[];
    void visitor(Element element) {
      final matches = _matchesType(element.widget, typeName);
      if (matches && (!existsOnly || _exists(element))) {
        results.add(element);
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visitor(root);
    return results;
  }

  static bool _containsLoader(Element root) {
    var found = false;
    void visitor(Element element) {
      if (found) return;
      final widget = element.widget;
      final isLoader = loaderTest?.call(widget) ?? false;
      if (isLoader && _exists(element)) {
        found = true;
        return;
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return found;
  }

  static bool _anyHittableLoader() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return false;
    return _containsLoader(root);
  }

  static bool _matchesKey(Key? widgetKey, String expected) {
    if (widgetKey == null) return false;
    if (widgetKey == Key(expected) || widgetKey == ValueKey(expected)) {
      return true;
    }
    if (widgetKey is ValueKey) {
      return widgetKey.value?.toString() == expected;
    }
    final label = widgetKey.toString();
    return label == "[<'$expected'>]" || label == '[<$expected>]';
  }

  static bool _matchesText(
    Widget widget,
    String expected, {
    bool ignoreCase = false,
    bool exact = false,
  }) {
    final data = _textOf(widget);
    if (data == null) return false;
    return _matchesNormalizedString(
      data,
      expected,
      ignoreCase: ignoreCase,
      exact: exact,
    );
  }

  /// Match [Semantics.label], or [Semantics.tooltip] when label is empty.
  static bool _matchesSemanticsLabel(
    Element element,
    String expected, {
    bool ignoreCase = false,
    bool exact = false,
  }) {
    final data = _semanticsLabelOf(element.widget);
    if (data == null || data.isEmpty) return false;
    return _matchesNormalizedString(
      data,
      expected,
      ignoreCase: ignoreCase,
      exact: exact,
    );
  }

  /// Exact match on [Semantics.identifier]. Accessibility identifiers are
  /// opaque ids, not display text, so substring and case folding do not apply.
  static bool _matchesSemanticsIdentifier(Element element, String expected) {
    final data = _semanticsIdentifierOn(element);
    if (data == null || data.isEmpty) return false;
    return data == expected.trim();
  }

  static bool _matchesSemanticsIdentifierOrDescendant(
    Element root,
    String expected,
  ) {
    if (_matchesSemanticsIdentifier(root, expected)) return true;
    var found = false;
    void visitor(Element element) {
      if (found) return;
      if (_matchesSemanticsIdentifier(element, expected)) {
        found = true;
        return;
      }
      element.visitChildren(visitor);
    }

    root.visitChildren(visitor);
    return found;
  }

  /// Combined with `key` or `type`, the identifier may sit on a wrapping
  /// [Semantics] ancestor or on a descendant of the typed control.
  static bool _matchesSemanticsIdentifierInScope(
    Element element,
    String expected,
  ) {
    if (_matchesSemanticsIdentifierOrDescendant(element, expected)) {
      return true;
    }
    var found = false;
    element.visitAncestorElements((ancestor) {
      if (found) return false;
      if (_isFannyHudMeta(ancestor.widget)) return false;
      if (_matchesSemanticsIdentifier(ancestor, expected)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  /// Identifier from the [Semantics] widget. The same value is what Flutter
  /// copies onto [SemanticsData.identifier] when the semantics tree is built.
  static String? _semanticsIdentifierOn(Element element) {
    return _semanticsIdentifierOf(element.widget);
  }

  static bool _matchesSemanticsLabelOrDescendant(
    Element root,
    String expected, {
    bool ignoreCase = false,
    bool exact = false,
  }) {
    if (_matchesSemanticsLabel(
      root,
      expected,
      ignoreCase: ignoreCase,
      exact: exact,
    )) {
      return true;
    }
    var found = false;
    void visitor(Element element) {
      if (found) return;
      if (_matchesSemanticsLabel(
        element,
        expected,
        ignoreCase: ignoreCase,
        exact: exact,
      )) {
        found = true;
        return;
      }
      element.visitChildren(visitor);
    }

    root.visitChildren(visitor);
    return found;
  }

  static bool _matchesNormalizedString(
    String data,
    String expected, {
    bool ignoreCase = false,
    bool exact = false,
  }) {
    if (exact) {
      final trimmed = data.trim();
      if (!ignoreCase) return trimmed == expected;
      return trimmed.toLowerCase() == expected.toLowerCase();
    }
    final normalizedData = _normalizeVisibleText(data);
    final normalizedExpected = _normalizeVisibleText(expected);
    final trimmed = normalizedData.trim();
    if (!ignoreCase) {
      return trimmed == normalizedExpected ||
          normalizedData.contains(normalizedExpected);
    }
    return normalizedData.toLowerCase().contains(
      normalizedExpected.toLowerCase(),
    );
  }

  /// NBSP and zero-width space often appear in copy from the web/CMS.
  static String _normalizeVisibleText(String value) {
    return value.replaceAll('\u00A0', ' ').replaceAll('\u200B', '');
  }

  static String? _textOf(Widget widget) {
    if (widget is Text) {
      return widget.data ?? widget.textSpan?.toPlainText();
    }
    if (widget is RichText) {
      return widget.text.toPlainText();
    }
    if (widget is EditableText) {
      return widget.controller.text;
    }
    return null;
  }

  static List<String> _collectTexts(Element root) {
    final texts = <String>[];
    void visitor(Element element) {
      final value = _textOf(element.widget)?.trim();
      if (value != null && value.isNotEmpty) {
        texts.add(value);
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return texts;
  }

  static bool _hasAncestorType(Element element, String typeName) {
    var found = false;
    _visitAncestors(element, (ancestor) {
      if (_matchesType(ancestor.widget, typeName)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static bool _hasAncestorKey(Element element, String keyName) {
    var found = false;
    _visitAncestors(element, (ancestor) {
      if (_matchesKey(ancestor.widget.key, keyName)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  /// When [key] and [text] are both set, the keyed widget matches if the
  /// text is on itself or any descendant (spot-style nested text).
  static bool _matchesTextOrDescendant(
    Element root,
    String expected, {
    bool ignoreCase = false,
    bool exact = false,
  }) {
    if (_matchesText(
      root.widget,
      expected,
      ignoreCase: ignoreCase,
      exact: exact,
    )) {
      return true;
    }
    var found = false;
    void visitor(Element element) {
      if (found) return;
      if (_matchesText(
        element.widget,
        expected,
        ignoreCase: ignoreCase,
        exact: exact,
      )) {
        found = true;
        return;
      }
      element.visitChildren(visitor);
    }

    root.visitChildren(visitor);
    return found;
  }

  /// Whether [element] or, when [descendants] is set, a child matches [pattern].
  /// Matches visible text and semantics label / tooltip.
  static bool _matchesTextRegex(
    Element element,
    RegExp pattern, {
    required bool descendants,
  }) {
    if (_widgetMatchesTextRegex(element.widget, pattern)) return true;
    if (!descendants) return false;
    var found = false;
    void visitor(Element child) {
      if (found) return;
      if (_widgetMatchesTextRegex(child.widget, pattern)) {
        found = true;
        return;
      }
      child.visitChildren(visitor);
    }

    element.visitChildren(visitor);
    return found;
  }

  static bool _widgetMatchesTextRegex(Widget widget, RegExp pattern) {
    final text = _textOf(widget);
    if (text != null &&
        (pattern.hasMatch(text) ||
            pattern.hasMatch(_normalizeVisibleText(text)))) {
      return true;
    }
    final label = _semanticsLabelOf(widget);
    return label != null && pattern.hasMatch(label);
  }

  /// `checked` from semantics, or from a checkbox, switch, or radio.
  /// `null` when the widget carries no checked state.
  static bool? _checkedState(Element element, {bool descendants = false}) {
    final own = _checkedOn(element.widget);
    if (own != null || !descendants) return own;
    bool? found;
    void visitor(Element current) {
      if (found != null) return;
      found = _checkedOn(current.widget);
      if (found != null) return;
      current.visitChildren(visitor);
    }

    element.visitChildren(visitor);
    return found;
  }

  static bool? _checkedOn(Widget widget) {
    if (widget is Semantics) {
      final checked = widget.properties.checked;
      if (checked != null) return checked;
    }
    if (widget is Checkbox) return widget.value;
    if (widget is CupertinoCheckbox) return widget.value;
    if (widget is Switch) return widget.value;
    if (widget is CupertinoSwitch) return widget.value;
    if (widget is CheckboxListTile) return widget.value;
    if (widget is SwitchListTile) return widget.value;
    if (widget is RadioListTile) return widget.checked;
    return null;
  }

  /// `selected` from semantics, or from a chip, tab, or list tile.
  /// `null` when the widget carries no selected state.
  static bool? _selectedState(Element element, {bool descendants = false}) {
    final own = _selectedOn(element.widget);
    if (own != null || !descendants) return own;
    bool? found;
    void visitor(Element current) {
      if (found != null) return;
      found = _selectedOn(current.widget);
      if (found != null) return;
      current.visitChildren(visitor);
    }

    element.visitChildren(visitor);
    return found;
  }

  static bool? _selectedOn(Widget widget) {
    if (widget is Semantics) {
      final selected = widget.properties.selected;
      if (selected != null) return selected;
    }
    if (widget is RawChip) return widget.selected;
    if (widget is ListTile) return widget.selected;
    if (widget is CheckboxListTile) return widget.selected;
    if (widget is SwitchListTile) return widget.selected;
    if (widget is RadioListTile) return widget.selected;
    return null;
  }

  /// Release (dart2js) minifies [Object.runtimeType] names. Prefer `is`
  /// checks; string fallback only outside release for unregistered types.
  static Map<String, bool Function(Widget)> get _typeMatchers => widgetTypes;

  static bool _matchesType(Widget widget, String typeName) {
    final matcher = _typeMatchers[typeName];
    if (matcher != null) return matcher(widget);
    if (kReleaseMode) return false;
    final runtime = widget.runtimeType.toString();
    return runtime == typeName || runtime.endsWith('.$typeName');
  }

  static bool _isActionablyEnabled(Element element) {
    final test = enabledTest;
    if (test == null) return true;
    return test(element);
  }

  /// Runs [action] at the start of a frame.
  ///
  /// Calling setState from the highlight timer (idle) makes LayoutBuilder
  /// defer its rebuild, then assert debugNeedsLayout on the next frame.
  static Future<void> _invokeOnFrame(Function action) async {
    final binding = WidgetsBinding.instance;
    final dialogsBefore = _dialogCount();
    final routesBefore = _topRouteSignature();
    final done = Completer<void>();
    Object? result;
    binding.scheduleFrameCallback((_) {
      try {
        result = action();
      } catch (error, stack) {
        if (!done.isCompleted) done.completeError(error, stack);
        return;
      }
      if (!done.isCompleted) done.complete();
    });
    binding.scheduleFrame();
    final frameGiveUp = DateTime.now().add(_frameWaitTimeout);
    while (!done.isCompleted) {
      if (DateTime.now().isAfter(frameGiveUp)) {
        // rAF never delivered the callback — invoke on the timer path.
        if (!done.isCompleted) {
          try {
            result = action();
            done.complete();
          } catch (error, stack) {
            done.completeError(error, stack);
          }
        }
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await done.future;
    await _awaitFrame();
    final pending = result;
    if (pending is! Future) return;

    // Async onTap must finish when it only saves and pops.
    // If it awaits showDialog, waiting here blocks the next step.
    final finished = Completer<void>();
    Object? error;
    StackTrace? stack;
    pending.then<void>(
      (_) {
        if (!finished.isCompleted) finished.complete();
      },
      onError: (Object thrown, StackTrace thrownStack) {
        error = thrown;
        stack = thrownStack;
        if (!finished.isCompleted) finished.complete();
      },
    );

    final asyncGiveUp = DateTime.now().add(const Duration(seconds: 8));
    while (!finished.isCompleted) {
      _throwIfStopped();
      await _awaitFrame();
      final openedDialog = _dialogCount() > dialogsBefore;
      final openedRoute = _topRouteSignature() != routesBefore;
      if (openedDialog || openedRoute) return;
      if (DateTime.now().isAfter(asyncGiveUp)) return;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    final thrown = error;
    final thrownStack = stack;
    if (thrown != null) {
      await Future<void>.error(thrown, thrownStack);
    }
    await _awaitFrame();
  }

  static String _topRouteSignature() {
    final routes = <String>[];
    for (final nav in _allNavigatorStates()) {
      if (!nav.mounted) continue;
      try {
        Route<dynamic>? top;
        nav.popUntil((route) {
          top = route;
          return true;
        });
        routes.add('${top?.runtimeType}:${top?.isCurrent}');
      } catch (_) {
        routes.add('locked');
      }
    }
    return routes.join('>');
  }

  /// onTap of a registered pin that wraps [element], if any.
  ///
  /// Walks outward so a tooltip gesture inside the pin loses to the pin
  /// callback. Large shapes can exceed the page-barrier cutoff.
  static VoidCallback? _markerTap(Element element) {
    if (pinTest == null) return null;
    VoidCallback? onTap;
    var foundPin = false;
    _visitAncestors(element, (ancestor) {
      final widget = ancestor.widget;
      if (widget is GestureDetector && widget.onTap != null) {
        onTap = widget.onTap;
      }
      if (_isPin(widget)) {
        foundPin = true;
        return false;
      }
      return true;
    });
    if (!foundPin) return null;
    return onTap;
  }

  static bool _hasPinAncestor(Element element) {
    if (pinTest == null) return false;
    var found = false;
    _visitAncestors(element, (ancestor) {
      if (_isPin(ancestor.widget)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static VoidCallback? _nearestDescendantTap(Element element) {
    VoidCallback? onTap;
    void visitor(Element current) {
      if (onTap != null) return;
      final widget = current.widget;
      if (widget is GestureDetector && widget.onTap != null) {
        final box = current.renderObject;
        if (box is RenderBox &&
            box.hasSize &&
            !box.size.isEmpty &&
            !_isPageBarrier(box.size)) {
          onTap = widget.onTap;
          return;
        }
      }
      current.visitChildren(visitor);
    }

    visitor(element);
    return onTap;
  }

  static bool _isPageBarrier(Size size) {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logical = view.physicalSize / view.devicePixelRatio;
    return size.width >= logical.width * 0.85 &&
        size.height >= logical.height * 0.5;
  }

  static bool _isInsideDropdownMenu(Element element) {
    if (!_isElementMounted(element)) return false;
    try {
      return _isDropdownPopupRoute(ModalRoute.of(element));
    } catch (_) {
      return false;
    }
  }

  /// Dropdown menu routes are often private types. Treat non-dialog
  /// [PopupRoute]s as the open menu (release-safe; no runtimeType strings).
  ///
  /// `RawDialogRoute` covers `DialogRoute` from the framework and from
  /// `package:material_ui` alike: both extend it, and it lives in
  /// `package:flutter/widgets.dart`, which neither package replaces.
  static bool _isDropdownPopupRoute(Route<dynamic>? route) {
    if (route is! PopupRoute) return false;
    if (route is DialogRoute) return false;
    if (route is RawDialogRoute) return false;
    if (route is ModalBottomSheetRoute) return false;
    if (_isDialogRoute(route)) return false;
    return true;
  }

  /// Like [Element.visitAncestorElements] but no-ops on deactivated elements.
  static void _visitAncestors(
    Element element,
    bool Function(Element ancestor) visitor,
  ) {
    if (!_isElementMounted(element)) return;
    try {
      element.visitAncestorElements(visitor);
    } catch (_) {
      // Deactivated between the mounted check and the walk.
    }
  }

  /// Re-find after highlight/scroll; locale rebuilds dispose the old element.
  static Future<Element> _resolveForAction(
    Map<String, dynamic> params, {
    required Element fallback,
  }) async {
    final fresh = _resolveFresh(params, requireVisible: true);
    if (fresh != null && _isElementMounted(fresh)) return fresh;
    if (_isElementMounted(fallback)) return fallback;
    final waited = await _waitForElement(params, requireVisible: true);
    return waited.element;
  }

  static bool _dropdownMenuIsOpen() => _topRouteIsDropdown();

  /// Closes a dropdown popup menu left covering the page (Search, etc.).
  static Future<void> _ensureDropdownMenuClosed() async {
    if (!_dropdownMenuIsOpen() && !_topRouteIsDropdown()) return;

    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (_dropdownMenuIsOpen() && DateTime.now().isBefore(deadline)) {
      _throwIfStopped();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await _awaitFrame();
    }
    if (_dropdownMenuIsOpen() || _topRouteIsDropdown()) {
      _dismissStuckDropdownRoutes();
      await _awaitFrame();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await _awaitFrame();
    }
  }

  static bool _topRouteIsDropdown() {
    for (final nav in _allNavigatorStates()) {
      if (!nav.mounted) continue;
      try {
        Route<dynamic>? top;
        nav.popUntil((route) {
          top = route;
          return true;
        });
        if (_isDropdownPopupRoute(top)) return true;
      } catch (_) {
        // Navigator locked or disposed.
      }
    }
    return false;
  }

  static void _dismissStuckDropdownRoutes() {
    for (final nav in _allNavigatorStates().reversed) {
      if (!nav.mounted) continue;
      try {
        Route<dynamic>? top;
        nav.popUntil((route) {
          top = route;
          return true;
        });
        if (!_isDropdownPopupRoute(top)) continue;
        nav.removeRoute(top!);
      } catch (_) {
        // Navigator locked or the route is already gone.
      }
    }
  }

  static List<NavigatorState> _allNavigatorStates() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final found = <NavigatorState>[];
    void visitor(Element element) {
      if (element is StatefulElement && element.state is NavigatorState) {
        found.add(element.state as NavigatorState);
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return found;
  }

  /// onTap of a host dropdown button under [element], if this target is the
  /// button rather than an item in the open menu.
  static VoidCallback? _dropdownButtonTap(Element element) {
    if (_isInsideDropdownMenu(element)) return null;
    if (dropdownButtonTest == null) return null;
    final button =
        _findDropdownDescendant(element) ?? _findDropdownAncestor(element);
    if (button == null) return null;

    GestureDetector? detector;
    void visitor(Element current) {
      if (detector != null) return;
      final widget = current.widget;
      if (widget is GestureDetector && widget.onTap != null) {
        detector = widget;
        return;
      }
      current.visitChildren(visitor);
    }

    visitor(button);
    return detector?.onTap;
  }

  static Element? _findDropdownAncestor(Element element) {
    Element? found;
    _visitAncestors(element, (ancestor) {
      if (_isDropdownButton(ancestor.widget)) {
        found = ancestor;
        return false;
      }
      return true;
    });
    return found;
  }

  static Element? _findDropdownDescendant(Element element) {
    Element? found;
    void visitor(Element current) {
      if (found != null) return;
      if (_isDropdownButton(current.widget)) {
        found = current;
        return;
      }
      current.visitChildren(visitor);
    }

    visitor(element);
    return found;
  }

  /// Exists: in the tree with a non-empty render box.
  static bool _exists(Element element) {
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox) return false;
    if (!renderObject.hasSize) return false;
    if (renderObject.size.isEmpty) return false;
    return true;
  }

  /// Visible: exists, on screen, and hit-testable (or a registered pin).
  static bool _isVisible(Element element) {
    return _visibilityReject(element) == _VisibilityReject.none;
  }

  static bool _isFannyHudMeta(Widget widget) =>
      widget is MetaData &&
      identical(widget.metaData, UiFlowConfig.hudHitTestToken);

  /// Fanny HUD is test chrome; ignore it in hit paths for flow actions.
  static bool _renderIsUnderFannyHud(RenderObject target) {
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

  /// True when the leaf of [hitResult] is the Fanny HUD.
  ///
  /// Overlay hit testing stops at the first child that hits, so the rest of
  /// the path is only that child's ancestors. Positioned and the Overlay sit
  /// outside the HUD [MetaData] and must not count as a separate cover.
  static bool _frontMostIsFannyHud(HitTestResult hitResult) {
    for (final entry in hitResult.path) {
      final target = entry.target;
      if (target is! RenderObject) continue;
      return _renderIsUnderFannyHud(target);
    }
    return false;
  }

  static _VisibilityReject _visibilityReject(Element element) {
    if (!_exists(element)) return _VisibilityReject.zeroSize;
    if (!_isOnScreen(element)) return _VisibilityReject.offscreen;
    final hit = _hitTestOutcome(element);
    if (hit == _HitOutcome.self) return _VisibilityReject.none;
    // Pins can sit under a viewer; the hit often lands on the viewer.
    // The pin callback is still the action.
    if (_hasPinAncestor(element)) return _VisibilityReject.none;
    if (hit == _HitOutcome.other) return _VisibilityReject.covered;
    return _VisibilityReject.notHitTestable;
  }

  static bool _isOnScreen(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize) return false;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logical = view.physicalSize / view.devicePixelRatio;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screen = Offset.zero & logical;
    return rect.overlaps(screen);
  }

  /// Same idea as Flutter's [Finder.hitTestable]: a hit at the center (then
  /// other points of the rect) must land on this render object or a descendant.
  /// Fanny HUD is test chrome. If its leaf absorbs the hit, the target is
  /// still treated as self: the rest of that path is overlay chrome.
  ///
  /// A hit that lands on an *ancestor* is not a cover: the target simply does
  /// not absorb pointers at that point (a large box whose content is centered,
  /// a tappable card around it). Only a front-most hit outside the target's
  /// own subtree means something is drawn on top. Without this a HUD over one
  /// probe point plus whitespace under the other reads as `covered`.
  static _HitOutcome _hitTestOutcome(Element element) {
    final point = _unobstructedLocalPoint(element);
    if (point != null) return _HitOutcome.self;
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) {
      return _HitOutcome.none;
    }
    var sawOtherHit = false;
    var sawUnobstructed = false;
    for (final local in _probeLocalPoints(box.size)) {
      switch (_classifyHitAt(box, local)) {
        case _HitOutcome.self:
          return _HitOutcome.self;
        case _HitOutcome.other:
          sawOtherHit = true;
        case _HitOutcome.none:
          sawUnobstructed = true;
      }
    }
    if (sawOtherHit) return _HitOutcome.other;
    if (sawUnobstructed) return _HitOutcome.self;
    return _HitOutcome.none;
  }

  /// Local points on [size] to probe for occlusion (center, then corners).
  static List<Offset> _probeLocalPoints(Size size) {
    final w = size.width;
    final h = size.height;
    final insetX = (w * 0.25).clamp(0.0, w);
    final insetY = (h * 0.25).clamp(0.0, h);
    final nearRight = (w * 0.75).clamp(0.0, w);
    final nearBottom = (h * 0.75).clamp(0.0, h);
    return [
      size.center(Offset.zero),
      Offset(insetX, insetY),
      Offset(nearRight, insetY),
      Offset(insetX, nearBottom),
      Offset(nearRight, nearBottom),
    ];
  }

  static _HitOutcome _classifyHitAt(RenderBox box, Offset local) {
    final global = box.localToGlobal(local);
    final hitResult = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hitResult, global, _viewIdFor(box));
    if (_frontMostIsFannyHud(hitResult)) return _HitOutcome.none;
    final front = _frontMostNonHud(hitResult);
    if (front == null) return _HitOutcome.none;
    if (front == box || _isRenderDescendantOf(front, box)) {
      return _HitOutcome.self;
    }
    if (_isRenderDescendantOf(box, front)) return _HitOutcome.none;
    return _HitOutcome.other;
  }

  /// First local point on [element] a person could press, or null.
  ///
  /// Accepts a hit on the target, a descendant, or an ancestor (e.g. the
  /// InkWell around an `Icon` found by `icon:`). Only a front-most hit
  /// outside that subtree counts as covered.
  static Offset? _unobstructedLocalPoint(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
    for (final local in _probeLocalPoints(box.size)) {
      switch (_classifyHitAt(box, local)) {
        case _HitOutcome.self:
          return local;
        case _HitOutcome.other:
          continue;
        case _HitOutcome.none:
          // Ancestor absorb, Fanny HUD, or empty — still pressable.
          return local;
      }
    }
    return null;
  }

  /// Global pointer position that can reach [element], preferring center.
  static Offset? _unobstructedGlobalPoint(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
    final local = _unobstructedLocalPoint(element);
    if (local == null) return null;
    return box.localToGlobal(local);
  }

  static bool _forcePointer(Map<String, dynamic> params) {
    if (UiFlowConfig.forcePointer) return true;
    final force = params['force'];
    return force == true || force == 'true';
  }

  static Duration _occlusionWait(Map<String, dynamic> params) {
    final seconds = params['timeoutSeconds'];
    if (seconds is num && seconds > 0) {
      return Duration(milliseconds: (seconds * 1000).round());
    }
    return UiFlowConfig.stepTimeout ?? const Duration(seconds: 5);
  }

  /// True when every corner of [element] lies inside the logical screen.
  ///
  /// Offscreen or clipped-by-scroll targets are never treated as covered —
  /// scroll them into view first, then hit-test.
  static bool _isFullyOnScreen(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return false;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final logical = view.physicalSize / view.devicePixelRatio;
    final screen = Offset.zero & logical;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return screen.contains(rect.topLeft) &&
        screen.contains(rect.topRight) &&
        screen.contains(rect.bottomLeft) &&
        screen.contains(rect.bottomRight);
  }

  /// Ensures [element] can receive a pointer, or throws naming the cover.
  ///
  /// Always scrolls an offscreen / partly-offscreen target into view before
  /// hit-testing (never reports those as covered). If the target then sits
  /// under a pinned bottom bar, FAB, keyboard or snackbar, scrolls it to the
  /// viewport centre (`alignment: 0.5`) and tries again, then waits for the
  /// cover to clear. [params] `"force": true` or [UiFlowConfig.forcePointer]
  /// skips the check.
  static Future<Element> _ensurePointerTarget(
    Element element,
    Map<String, dynamic> params,
  ) async {
    if (_forcePointer(params)) return element;

    // Offscreen first — never hit-test a scrolled-away target as "covered".
    if (!_isFullyOnScreen(element)) {
      await _ensureVisible(element, alignment: 0.0);
      await _settleUi();
      element = _resolveFresh(params, requireVisible: false) ?? element;
    }

    if (_unobstructedLocalPoint(element) != null) return element;

    // Covered by pinned chrome after coming into view: centre it.
    await _ensureVisible(element, alignment: 0.5);
    await _settleUi();
    element = _resolveFresh(params, requireVisible: false) ?? element;
    if (_unobstructedLocalPoint(element) != null) return element;

    final timeout = _occlusionWait(params);
    final deadline = DateTime.now().add(timeout);
    var centeredOnce = true;
    while (DateTime.now().isBefore(deadline)) {
      _throwIfStopped();
      await _awaitIfPaused();
      await Future<void>.delayed(UiFlowConfig.settlePollInterval);
      await _awaitFrame();
      element = _resolveFresh(params, requireVisible: false) ?? element;
      if (!_isElementMounted(element)) continue;
      if (!_isFullyOnScreen(element)) {
        await _ensureVisible(element, alignment: 0.0);
        centeredOnce = false;
        continue;
      }
      if (_unobstructedLocalPoint(element) != null) return element;
      if (!centeredOnce) {
        await _ensureVisible(element, alignment: 0.5);
        centeredOnce = true;
      }
    }

    final cover = _hitTestWinnerLabel(element) ?? 'another widget';
    final target = _describeMatch(params);
    throw StateError(
      'Cannot press $target: covered by $cover. '
      'Dismiss the overlay, or set "force": true on the step '
      '(or UiFlowConfig.forcePointer) to skip this check.',
    );
  }

  /// Front-most render object in [hitResult] that is not Fanny HUD chrome.
  static RenderObject? _frontMostNonHud(HitTestResult hitResult) {
    for (final entry in hitResult.path) {
      final target = entry.target;
      if (target is! RenderObject) continue;
      if (_renderIsUnderFannyHud(target)) continue;
      return target;
    }
    return null;
  }

  static bool _isRenderDescendantOf(RenderObject node, RenderObject ancestor) {
    RenderObject? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parent;
    }
    return false;
  }

  static bool _isElementMounted(Element element) {
    try {
      return element.mounted;
    } catch (_) {
      return false;
    }
  }

  /// Compact signature used by retryTapIfNoChange.
  ///
  /// Includes each navigator's top route and open dialogs. A release dialog
  /// adds no keys, so a keys-only signature treated it as a missed tap and
  /// the retry confirmed Release.
  static String _uiSignature() {
    final keys = _collectVisibleKeys();
    final routes = <String>[];
    for (final nav in _allNavigatorStates()) {
      if (!nav.mounted) continue;
      try {
        Route<dynamic>? top;
        nav.popUntil((route) {
          top = route;
          return true;
        });
        routes.add(top?.runtimeType.toString() ?? 'none');
      } catch (_) {
        routes.add('locked');
      }
    }
    final dialogs = _dialogCount();
    final loader = _anyHittableLoader() ? 'loading' : 'idle';
    return '${routes.join('>')}|dialogs=$dialogs|$loader|${keys.join(',')}';
  }

  /// Wait until frames share the same signature and no loader, capped.
  static Future<void> _settleUi() async {
    final deadline = DateTime.now().add(UiFlowConfig.settleTimeout);
    final needed = UiFlowConfig.settleStableFrames;
    final poll = UiFlowConfig.settlePollInterval;
    String? previous;
    var stableCount = 0;
    while (DateTime.now().isBefore(deadline)) {
      _throwIfStopped();
      await _awaitIfPaused();
      await _awaitFrame();
      final current = _uiSignature();
      final loading = _anyHittableLoader();
      if (!loading && previous == current) {
        stableCount++;
        if (stableCount >= needed) return;
      } else {
        stableCount = 0;
      }
      previous = current;
      await Future<void>.delayed(poll);
    }
  }

  static int _indexFrom(Map<String, dynamic> params) {
    return _intParam(params['index'], fallback: 0);
  }

  static int _textIndexFrom(Map<String, dynamic> params) {
    return _intParam(params['textIndex'], fallback: 0);
  }

  static int _intParam(dynamic raw, {required int fallback}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static Duration _timeoutFrom(Map<String, dynamic> params) {
    final seconds = params['timeoutSeconds'];
    if (seconds is num) {
      return Duration(milliseconds: (seconds * 1000).round());
    }
    return UiFlowConfig.waitTimeout;
  }

  static String _describeMatch(Map<String, dynamic> params) {
    final parts = <String>[
      if (params['key'] != null) 'key=${params['key']}',
      if (params['text'] != null) 'text=${params['text']}',
      if (params['label'] != null) 'label=${params['label']}',
      if (params['identifier'] != null) 'identifier=${params['identifier']}',
      if (params['type'] != null) 'type=${params['type']}',
      if (params['icon'] != null) 'icon=${params['icon']}',
      if (params['withinType'] != null) 'within=${params['withinType']}',
      if (params['withinKey'] != null) 'withinKey=${params['withinKey']}',
      if (params['scopeType'] != null) 'scope=${params['scopeType']}',
      if (params['below'] != null) 'below=${_describeNested(params['below'])}',
      if (params['above'] != null) 'above=${_describeNested(params['above'])}',
      if (params['enabled'] == true) 'enabled=true',
      if (params['ignoreCase'] == true) 'ignoreCase=true',
      if (params['visible'] == true) 'visible=true',
      if (params['unique'] == true) 'unique=true',
      if (params['index'] != null) 'index=${params['index']}',
    ];
    return parts.isEmpty ? '(unspecified)' : parts.join(', ');
  }

  static String _describeNested(Object? raw) {
    if (raw is! Map) return raw.toString();
    return _describeMatch(Map<String, dynamic>.from(raw));
  }

  static AxisDirection _scrollDirectionFrom(Object? raw) {
    final value = (raw as String?)?.trim().toLowerCase();
    return switch (value) {
      'up' => AxisDirection.up,
      'left' => AxisDirection.left,
      'right' => AxisDirection.right,
      _ => AxisDirection.down,
    };
  }

  /// Advances a scrollable ~80% of the viewport. Returns false at end of list.
  static Future<bool> _nudgeScrollable({
    required Map<String, dynamic> params,
    required AxisDirection direction,
  }) async {
    final scrollable = _findScrollableForNudge(params, direction);
    if (scrollable == null) return false;
    try {
      final position = scrollable.position;
      if (!position.hasPixels) return false;
      final delta = position.viewportDimension * 0.8;
      final signed = switch (direction) {
        AxisDirection.down || AxisDirection.right => delta,
        AxisDirection.up || AxisDirection.left => -delta,
      };
      final next = (position.pixels + signed).clamp(
        0.0,
        position.maxScrollExtent,
      );
      if (next == position.pixels) return false;
      // Ghost finger: finger slides opposite the content jump so viewers
      // read it as a scroll swipe (down nudge → finger moves up).
      final start = _viewportCenter();
      final fingerDir = switch (direction) {
        AxisDirection.down => AxisDirection.up,
        AxisDirection.up => AxisDirection.down,
        AxisDirection.right => AxisDirection.left,
        AxisDirection.left => AxisDirection.right,
      };
      final end = _swipeEndFromViewport(start, fingerDir);
      await _emitGhostPath(kind: UiGhostKind.scroll, start: start, end: end);
      position.jumpTo(next);
      await _awaitFrame();
      return true;
    } catch (_) {
      return false;
    }
  }

  static ScrollableState? _findScrollableForNudge(
    Map<String, dynamic> params,
    AxisDirection direction,
  ) {
    final withinKey = params['withinKey'] as String?;
    final axis =
        direction == AxisDirection.left || direction == AxisDirection.right
        ? Axis.horizontal
        : Axis.vertical;

    // Prefer the innermost scrollable under withinKey so nested lists
    // (e.g. Ideas shelf inside a page ListView) get the nudge.
    if (withinKey != null) {
      final scoped = _findScrollableUnderKey(withinKey, axis);
      if (scoped != null) return scoped;
    }

    ScrollableState? best;
    var bestExtent = -1.0;
    void visitor(Element element) {
      if (_isFannyHudMeta(element.widget)) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize && state.position.axis == axis) {
          final extent = axis == Axis.vertical
              ? box.size.height
              : box.size.width;
          if (extent > bestExtent) {
            bestExtent = extent;
            best = state;
          }
        }
      }
      element.visitChildren(visitor);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visitor(root);
    return best;
  }

  /// Smallest (innermost) scrollable under a keyed ancestor.
  static ScrollableState? _findScrollableUnderKey(String keyName, Axis axis) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;

    Element? keyed;
    void findKey(Element element) {
      if (keyed != null || _isFannyHudMeta(element.widget)) return;
      if (_matchesKey(element.widget.key, keyName)) {
        keyed = element;
        return;
      }
      element.visitChildren(findKey);
    }

    findKey(root);
    final scope = keyed;
    if (scope == null) return null;

    ScrollableState? best;
    var bestExtent = double.infinity;
    void visitor(Element element) {
      if (_isFannyHudMeta(element.widget)) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize && state.position.axis == axis) {
          final extent = axis == Axis.vertical
              ? box.size.height
              : box.size.width;
          // Innermost: prefer the smallest viewport under the key.
          if (extent < bestExtent) {
            bestExtent = extent;
            best = state;
          }
        }
      }
      element.visitChildren(visitor);
    }

    // Include the keyed node itself (key on ListView / ScrollView).
    visitor(scope);
    return best;
  }

  static Offset _centerOf(Element element) {
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize) {
      throw StateError('Widget is not hittable');
    }
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  static Offset _viewportCenter() {
    final views = RendererBinding.instance.renderViews;
    if (views.isEmpty) {
      throw StateError('No render view for swipe');
    }
    final size = views.first.size;
    return Offset(size.width / 2, size.height / 2);
  }

  static Offset _swipeEnd(
    Offset start,
    AxisDirection direction,
    Element element,
  ) {
    final box = element.renderObject;
    final size = box is RenderBox && box.hasSize
        ? box.size
        : const Size(200, 200);
    final distance = switch (direction) {
      AxisDirection.up || AxisDirection.down => size.height * 0.4,
      AxisDirection.left || AxisDirection.right => size.width * 0.4,
    };
    return _offsetInDirection(start, direction, distance);
  }

  static Offset _swipeEndFromViewport(Offset start, AxisDirection direction) {
    final views = RendererBinding.instance.renderViews;
    final size = views.isEmpty ? const Size(400, 800) : views.first.size;
    final distance = switch (direction) {
      AxisDirection.up || AxisDirection.down => size.height * 0.4,
      AxisDirection.left || AxisDirection.right => size.width * 0.4,
    };
    return _offsetInDirection(start, direction, distance);
  }

  static Offset _offsetInDirection(
    Offset start,
    AxisDirection direction,
    double distance,
  ) {
    return switch (direction) {
      AxisDirection.down => Offset(start.dx, start.dy + distance),
      AxisDirection.up => Offset(start.dx, start.dy - distance),
      AxisDirection.right => Offset(start.dx + distance, start.dy),
      AxisDirection.left => Offset(start.dx - distance, start.dy),
    };
  }

  static Future<void> _pointerTap(Element element) async {
    final position = _unobstructedGlobalPoint(element) ?? _centerOf(element);
    final viewId = _viewIdFor(element.renderObject as RenderBox);
    final pointer = _nextPointer();
    _handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    _handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await _awaitFrame();
  }

  static Future<void> _pointerPress(
    Element element, {
    required Duration hold,
  }) async {
    final position = _unobstructedGlobalPoint(element) ?? _centerOf(element);
    final viewId = _viewIdFor(element.renderObject as RenderBox);
    final pointer = _nextPointer();
    _handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await Future<void>.delayed(hold);
    _handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await _awaitFrame();
  }

  static Future<void> _pointerDrag({
    required Offset start,
    required Offset end,
    UiGhostKind ghostKind = UiGhostKind.drag,
  }) async {
    await _emitGhostPath(kind: ghostKind, start: start, end: end);
    final viewId =
        WidgetsBinding.instance.platformDispatcher.views.first.viewId;
    final pointer = _nextPointer();
    _handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: start,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 16));
    const steps = 8;
    var previous = start;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final next = Offset.lerp(start, end, t)!;
      _handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          position: next,
          delta: next - previous,
          kind: PointerDeviceKind.touch,
          viewId: viewId,
        ),
      );
      previous = next;
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    _handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: end,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await _awaitFrame();
  }

  /// Scrolls the last off-screen match into view. Long lists can build
  /// every row, so a match may exist below the fold.
  static Future<void> revealText(
    String text, {
    bool last = false,
    bool ignoreCase = true,
  }) async {
    final matches = _findAll({'text': text, 'ignoreCase': ignoreCase});
    if (matches.isEmpty) return;
    final target = last ? matches.last : matches.first;
    if (!_isElementMounted(target)) return;
    await _ensureVisible(target);
  }

  static Future<void> _ensureVisible(
    Element element, {
    double alignment = 0.5,
  }) async {
    try {
      await Scrollable.ensureVisible(
        element,
        duration: UiFlowConfig.ensureVisibleDuration,
        alignment: alignment,
        curve: Curves.easeOut,
      );
      await _awaitFrame();
    } catch (_) {
      // No scrollable ancestor — ignore.
    }
  }

  static Future<void> _highlight(
    Element element, {
    Map<String, dynamic>? params,
    UiGhostKind ghostKind = UiGhostKind.approach,
    Duration? ghostHold,
  }) async {
    final target = _highlightTarget(element, params: params);
    Rect? rectGetter() => _globalRectOf(target);
    if (UiFlowConfig.ghostFingerActive) {
      final cue = onGhostCue;
      if (cue != null) {
        await cue(
          UiGhostCue.point(
            kind: ghostKind,
            targetRect: rectGetter,
            hold: ghostHold,
          ),
        );
      }
    }
    final callback = onHighlight;
    if (callback != null) {
      await callback(rectGetter);
      return;
    }
    final leadIn = UiFlowConfig.highlightLeadIn;
    if (leadIn > Duration.zero) {
      await Future<void>.delayed(leadIn);
    }
  }

  static void _finishHighlight() {
    onHighlightDone?.call();
    onGhostCueDone?.call();
  }

  static Future<void> _emitGhostPath({
    required UiGhostKind kind,
    required Offset start,
    required Offset end,
  }) async {
    if (!UiFlowConfig.ghostFingerActive) return;
    final cue = onGhostCue;
    if (cue == null) return;
    await cue(UiGhostCue.path(kind: kind, pathStart: start, pathEnd: end));
  }

  /// Prefer a compact visible control over a large keyed wrapper.
  static Element _highlightTarget(
    Element element, {
    Map<String, dynamic>? params,
  }) {
    final text = params?['text'] as String?;
    final ignoreCase = params?['ignoreCase'] as bool? ?? false;
    if (text != null) {
      final textEl = _smallestMatchingText(
        element,
        text,
        ignoreCase: ignoreCase,
      );
      if (textEl != null) return textEl;
    }

    final box = element.renderObject;
    if (box is RenderBox && box.hasSize && _isPageBarrier(box.size)) {
      final compact = _nearestDescendantTapElement(element);
      if (compact != null) return compact;
    }
    return element;
  }

  static Rect? _globalRectOf(Element element) {
    if (!element.mounted) return null;
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final topLeft = box.localToGlobal(Offset.zero);
    final bottomRight = box.localToGlobal(
      Offset(box.size.width, box.size.height),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }

  static Element? _smallestMatchingText(
    Element root,
    String expected, {
    required bool ignoreCase,
  }) {
    Element? best;
    var bestArea = double.infinity;
    void visitor(Element element) {
      final widget = element.widget;
      if ((widget is Text || widget is RichText) &&
          _matchesText(widget, expected, ignoreCase: ignoreCase) &&
          _isOnScreen(element)) {
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize) {
          final area = box.size.width * box.size.height;
          if (area > 0 && area < bestArea) {
            bestArea = area;
            best = element;
          }
        }
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return best;
  }

  static Element? _nearestDescendantTapElement(Element element) {
    Element? found;
    void visitor(Element current) {
      if (found != null) return;
      final widget = current.widget;
      if (widget is GestureDetector && widget.onTap != null) {
        final box = current.renderObject;
        if (box is RenderBox &&
            box.hasSize &&
            !box.size.isEmpty &&
            !_isPageBarrier(box.size)) {
          found = current;
          return;
        }
      }
      current.visitChildren(visitor);
    }

    visitor(element);
    return found;
  }

  static _DragPlacement _dragPlacementFrom(Object? raw) {
    final value = raw?.toString().trim().toLowerCase();
    return switch (value) {
      'before' => _DragPlacement.before,
      'center' => _DragPlacement.center,
      'after' => _DragPlacement.after,
      null || '' => _DragPlacement.threshold,
      _ => throw ArgumentError(
        'ui.drag placement must be before, center, or after '
        '(got "$raw")',
      ),
    };
  }

  /// Pointer long-press + drag from [from] onto [to].
  ///
  /// Default [placement] keeps the historical 70% drop so reorder
  /// thresholds (e.g. drag_anim 55%) still fire. `before` / `center` /
  /// `after` pin the drop on the dominant axis.
  static Future<void> _dragElementTo(
    Element from,
    Element to, {
    required Duration hold,
    required Duration settle,
    _DragPlacement placement = _DragPlacement.threshold,
  }) async {
    if (!_isElementMounted(from) || !_isElementMounted(to)) {
      throw StateError('Widget was deactivated before drag');
    }
    final fromBox = from.renderObject;
    final toBox = to.renderObject;
    if (fromBox is! RenderBox ||
        toBox is! RenderBox ||
        !fromBox.hasSize ||
        !toBox.hasSize ||
        fromBox.size.isEmpty ||
        toBox.size.isEmpty) {
      throw StateError('Drag source or target is not hittable');
    }

    final start = fromBox.localToGlobal(fromBox.size.center(Offset.zero));
    final toTopLeft = toBox.localToGlobal(Offset.zero);
    final toRect = Rect.fromLTWH(
      toTopLeft.dx,
      toTopLeft.dy,
      toBox.size.width,
      toBox.size.height,
    );
    final toCenter = toRect.center;
    final delta = toCenter - start;
    final prefersVertical = delta.dy.abs() >= delta.dx.abs();
    final Offset end;
    switch (placement) {
      case _DragPlacement.center:
        end = toCenter;
      case _DragPlacement.before:
        end = prefersVertical
            ? Offset(toCenter.dx, toRect.top + toRect.height * 0.15)
            : Offset(toRect.left + toRect.width * 0.15, toCenter.dy);
      case _DragPlacement.after:
        end = prefersVertical
            ? Offset(toCenter.dx, toRect.bottom - toRect.height * 0.15)
            : Offset(toRect.right - toRect.width * 0.15, toCenter.dy);
      case _DragPlacement.threshold:
        if (prefersVertical) {
          final movingDown = delta.dy > 0;
          final y = movingDown
              ? toRect.top + toRect.height * 0.70
              : toRect.bottom - toRect.height * 0.70;
          end = Offset(toCenter.dx, y);
        } else {
          final movingRight = delta.dx > 0;
          final x = movingRight
              ? toRect.left + toRect.width * 0.70
              : toRect.right - toRect.width * 0.70;
          end = Offset(x, toCenter.dy);
        }
    }

    final viewId = _viewIdFor(fromBox);
    final pointer = _nextPointer();

    // Expanded Follow HUD sits bottom-right over Done; without this the
    // drop lands on the panel and DragTarget never accepts.
    passPointersThroughHud.value = true;
    await _awaitFrame();
    await _emitGhostPath(kind: UiGhostKind.drag, start: start, end: end);
    try {
      _handlePointerEvent(
        PointerDownEvent(
          pointer: pointer,
          position: start,
          kind: PointerDeviceKind.touch,
          viewId: viewId,
        ),
      );
      await Future<void>.delayed(hold);
      _throwIfStopped();

      const steps = 12;
      var previous = start;
      for (var i = 1; i <= steps; i++) {
        _throwIfStopped();
        final next = Offset.lerp(start, end, i / steps)!;
        _handlePointerEvent(
          PointerMoveEvent(
            pointer: pointer,
            position: next,
            delta: next - previous,
            kind: PointerDeviceKind.touch,
            viewId: viewId,
          ),
        );
        previous = next;
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }

      await Future<void>.delayed(settle);
      _handlePointerEvent(
        PointerUpEvent(
          pointer: pointer,
          position: end,
          kind: PointerDeviceKind.touch,
          viewId: viewId,
        ),
      );
      await _awaitFrame();
    } finally {
      passPointersThroughHud.value = false;
    }
  }

  static Future<void> _tapElement(
    Element element, {
    bool useGestureCallback = true,
  }) async {
    // Map markers live under InteractiveViewer transforms; invoking a compact
    // ancestor GestureDetector.onTap is more reliable than synthetic pointers.
    // Skip huge page-level detectors (e.g. tap-to-dismiss keyboard wrappers).
    if (useGestureCallback) {
      // Some buttons keep their detector under the keyed
      // widget. A synthetic pointer often misses it on web.
      final directTap = buttonTapResolver?.call(element);
      if (directTap != null) {
        await _invokeOnFrame(directTap);
        return;
      }

      // Pointer taps can rebuild a dropdown mid-gesture and fire twice.
      // Invoke the button once, and never while the menu is open.
      if (!_isInsideDropdownMenu(element)) {
        final openDropdown = _dropdownButtonTap(element);
        if (openDropdown != null) {
          if (!_dropdownMenuIsOpen()) {
            await _invokeOnFrame(openDropdown);
          }
          return;
        }
      }

      // A pin key can sit on an icon inside the pin's gesture detector.
      // A child tooltip, or a large box skipped as a page barrier, would
      // miss the pin callback.
      final markerTap = _markerTap(element);
      if (markerTap != null) {
        await _invokeOnFrame(markerTap);
        return;
      }

      // The key often sits on the widget whose child is the real onTap
      // (space cards). The list ancestor only unfocuses and would skip select.
      final innerTap = _nearestDescendantTap(element);
      if (innerTap != null) {
        await _invokeOnFrame(innerTap);
        return;
      }

      GestureDetector? detector;
      _visitAncestors(element, (ancestor) {
        final widget = ancestor.widget;
        if (widget is! GestureDetector || widget.onTap == null) {
          return true;
        }
        final box = ancestor.renderObject;
        if (box is! RenderBox || !box.hasSize) return true;
        // Skip page-level dismiss barriers. Map markers can be wide.
        if (_isPageBarrier(box.size)) return true;
        detector = widget;
        return false;
      });
      final onTap = detector?.onTap;
      if (onTap != null) {
        await _invokeOnFrame(onTap);
        return;
      }
    }

    if (!_isElementMounted(element)) {
      throw StateError('Widget was deactivated before tap');
    }
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize) {
      throw StateError('Widget is not hittable');
    }
    final position =
        _unobstructedGlobalPoint(element) ??
        box.localToGlobal(box.size.center(Offset.zero));
    final viewId = _viewIdFor(box);

    final down = PointerDownEvent(
      pointer: _nextPointer(),
      position: position,
      kind: PointerDeviceKind.touch,
      viewId: viewId,
    );
    _handlePointerEvent(down);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    _handlePointerEvent(
      PointerUpEvent(
        pointer: down.pointer,
        position: position,
        kind: PointerDeviceKind.touch,
        viewId: viewId,
      ),
    );
    await _awaitFrame();
  }

  static int _pointer = 1000;
  static int _nextPointer() => ++_pointer;

  /// Dispatches a pointer event marked as Fanny-synthesized.
  static void _handlePointerEvent(PointerEvent event) {
    synthesizingPointers = true;
    try {
      WidgetsBinding.instance.handlePointerEvent(event);
    } finally {
      synthesizingPointers = false;
    }
  }

  static int _viewIdFor(RenderBox box) {
    try {
      return WidgetsBinding.instance.platformDispatcher.views.first.viewId;
    } catch (_) {
      return 0;
    }
  }

  /// Test seam for [_notifyTextChanged]: the full `enterText` path waits on
  /// frames, which the automated test binding does not produce.
  @visibleForTesting
  static void debugNotifyTextChanged(EditableTextState state, String text) {
    _notifyTextChanged(state, text);
  }

  /// Prefers the TextEditingController so listeners update.
  ///
  /// In Demo, types one character at a time so the field looks human.
  static Future<void> _setEditableText(
    EditableTextState state,
    String text,
  ) async {
    final interval = UiFlowConfig.typeCharInterval;
    if (interval <= Duration.zero || text.isEmpty) {
      final value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      state.widget.controller.value = value;
      state.updateEditingValue(value);
      _notifyTextChanged(state, text);
      return;
    }

    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      _throwIfStopped();
      await _awaitIfPaused();
      buffer.write(text[i]);
      final partial = buffer.toString();
      final value = TextEditingValue(
        text: partial,
        selection: TextSelection.collapsed(offset: partial.length),
      );
      state.widget.controller.value = value;
      state.updateEditingValue(value);
      _notifyTextChanged(state, partial);
      await _awaitFrame();
      await Future<void>.delayed(interval);
    }
  }

  /// Short pause after a visual Demo action so the result is readable.
  static Future<void> _demoDwell() async {
    final dwell = UiFlowConfig.actionDwell;
    if (dwell <= Duration.zero) return;
    _throwIfStopped();
    await Future<void>.delayed(dwell);
  }

  /// Runs the field's `onChanged` after a programmatic value.
  ///
  /// [EditableText.onChanged] is the app's own callback in every dialect:
  /// `TextField`, `CupertinoTextField` and the `package:material_ui` fields
  /// each pass their `onChanged` straight to it, and so does any custom field
  /// built on `EditableText`. Preferring it over a walk for a `TextField`
  /// keeps typing working when the field is not the framework's own class.
  static void _notifyTextChanged(EditableTextState state, String text) {
    final onChanged = state.widget.onChanged;
    if (onChanged != null) {
      onChanged(text);
      return;
    }
    state.context.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is TextField) {
        widget.onChanged?.call(text);
        return false;
      }
      return true;
    });
  }

  static EditableTextState? _findEditable(Element from) {
    EditableTextState? found;
    void visitor(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visitor);
    }

    visitor(from);
    if (found != null) return found;

    Element? walk = from;
    while (walk != null) {
      if (walk is StatefulElement && walk.state is EditableTextState) {
        return walk.state as EditableTextState;
      }
      Element? parent;
      walk.visitAncestorElements((ancestor) {
        parent = ancestor;
        return false;
      });
      walk = parent;
    }
    return found;
  }

  static NavigatorState? _findNavigatorState() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    NavigatorState? found;
    void visitor(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is NavigatorState) {
        found = element.state as NavigatorState;
      }
      element.visitChildren(visitor);
    }

    visitor(root);
    return found;
  }
}

class _WaitResult {
  const _WaitResult({required this.element, required this.matchedCount});

  final Element element;
  final int matchedCount;
}
