import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:fanny/src/engine/fanny_assets.dart';
import 'package:fanny/src/engine/fanny_step_capture.dart';
import 'package:fanny/src/models/flow_definition.dart';

/// How fast the live UI driver paces highlights / settle / screenshots.
enum UiFlowPace {
  /// Watchable: highlight lead-in, full settle, filmstrip PNGs.
  follow,

  /// Skip artificial delays; still wait for real UI / network.
  fast,

  /// Polished live demo: human typing, tap cues, dwell, narration.
  demo,
}

/// Runtime knobs for in-app UI flows (Fanny flow).
class UiFlowConfig {
  UiFlowConfig._();

  /// MetaData token on the live HUD so hit-tests can ignore it.
  static final Object hudHitTestToken = Object();

  /// Live pace (HUD toggles this). Defaults to [UiFlowPace.fast].
  static final ValueNotifier<UiFlowPace> pace = ValueNotifier(UiFlowPace.fast);

  /// Pace restored by [resetPace] after a HUD session.
  ///
  /// Set via [configure]; hosts that want Follow by default (e.g. the demo)
  /// pass `pace: UiFlowPace.follow` once at startup.
  static UiFlowPace _defaultPace = UiFlowPace.fast;

  static bool get isFast => pace.value == UiFlowPace.fast;

  static bool get isDemo => pace.value == UiFlowPace.demo;

  /// Ring appears and the action runs while it is still visible.
  static Duration get highlightLeadIn {
    if (isFast) return Duration.zero;
    if (isDemo) return const Duration(milliseconds: 280);
    return const Duration(milliseconds: 160);
  }

  /// Fade after the action. Does not block the next step.
  static Duration get highlightFadeOut {
    if (isFast) return const Duration(milliseconds: 80);
    if (isDemo) return const Duration(milliseconds: 200);
    return const Duration(milliseconds: 140);
  }

  /// Default wait for a key/text/type to appear.
  static Duration waitTimeout = const Duration(seconds: 15);

  /// Cap for the post-action settle (loaders / route change).
  static Duration get settleTimeout {
    if (isFast) return const Duration(milliseconds: 600);
    if (isDemo) return const Duration(seconds: 3);
    return const Duration(seconds: 2);
  }

  /// Stable frames required before settle returns.
  static int get settleStableFrames => isFast ? 1 : 2;

  /// Delay between settle polls.
  static Duration get settlePollInterval {
    if (isFast) return const Duration(milliseconds: 16);
    return const Duration(milliseconds: 40);
  }

  /// Scroll animation when bringing a match on screen.
  static Duration get ensureVisibleDuration {
    if (isFast) return Duration.zero;
    if (isDemo) return const Duration(milliseconds: 480);
    return const Duration(milliseconds: 200);
  }

  /// Pause after a visual action so the result is readable in Demo.
  static Duration get actionDwell =>
      isDemo ? const Duration(milliseconds: 700) : Duration.zero;

  /// Delay between characters when Demo types into a field.
  static Duration get typeCharInterval =>
      isDemo ? const Duration(milliseconds: 40) : Duration.zero;

  /// When true, capture a success PNG for Time Machine after each step.
  ///
  /// Follow and Fast capture one bounded frame per step (after the action).
  /// Demo skips them: the walkthrough does not open Time Machine mid-run,
  /// and an unbounded `toImage` on Mobile Safari used to freeze the tap cue.
  /// Named `ui.screenshot` steps still capture in every pace.
  static bool get captureSuccessScreenshots =>
      pace.value == UiFlowPace.follow || pace.value == UiFlowPace.fast;

  /// Capture the screenshot that goes with a failed step.
  ///
  /// True everywhere a person is looking: the failure PNG is what the HUD
  /// shows and what a Cucumber report attaches, and it is the evidence the
  /// whole report is for.
  ///
  /// Set it false where there is no one to look and no frame to capture — a
  /// `flutter test` gate, above all. A widget test drives a fake clock, and
  /// the capture is real async that never completes under one, so a failing
  /// step would hang instead of reporting itself: the run would die of the
  /// harness timeout and say nothing about the step that broke. Everything
  /// else in the failure context (the finder that missed, the candidates it
  /// saw, the screen outline) is collected synchronously and still arrives.
  static bool captureFailureScreenshots = true;

  /// How long any one step's handler may take before the step is failed.
  ///
  /// Null by default outside Demo: no step has a ceiling unless somebody
  /// asks for one. A flow sets `timeoutSeconds` on the step that talks to
  /// something slow, and a host sets this once for every step in the app.
  /// A CI gate is the obvious place for it — a wedged step there costs a
  /// whole run — but `fanny_gate --install` does not set it for you.
  ///
  /// Demo always applies [demoStepTimeout] when this is null, so a wedged
  /// tap / settle / frame wait cannot freeze the walkthrough silently.
  ///
  /// Measured on the real clock and polled, never with `Future.timeout`: a
  /// widget test drives a fake clock, where a timer-based budget would fire
  /// after a few hundred pumps and fail every long step for no reason.
  ///
  /// Dart cannot cancel a future. The step stops waiting and is reported
  /// failed, naming the budget it passed; the handler's work may still land
  /// afterwards. That is strictly better than a run nobody can read.
  static Duration? stepTimeout;

  /// Ceiling used for every Demo step when [stepTimeout] is null.
  static const Duration demoStepTimeout = Duration(seconds: 45);

  /// When true, tap once more if the UI signature did not change.
  static bool retryTapIfNoChange = true;

  /// Capture app logs and uncaught errors on each step result.
  ///
  /// Off by default. When on, Fanny records `print` / `debugPrint`, lines
  /// passed to [recordAppLog], and uncaught [FlutterError] /
  /// [PlatformDispatcher] errors while the step handler runs. Host error
  /// handlers stay in the chain.
  static bool captureAppLogs = false;

  /// Fail a step that saw an uncaught app error.
  ///
  /// Implies capture for that step even when [captureAppLogs] is false.
  /// Off by default: the error is still recorded when capture is on, and
  /// the step keeps the outcome its handler returned.
  static bool failOnAppError = false;

  /// Records [message] on the current step when log capture is active.
  ///
  /// Use this for host loggers that do not go through `print`.
  static void recordAppLog(String message) {
    FannyStepCapture.recordLog(message);
  }

  /// When true, pointer actions skip the occluded-tap check.
  ///
  /// Per-step `"force": true` does the same for one step. Prefer clearing
  /// the overlay; this is an escape hatch for hosts that intentionally tap
  /// through a barrier.
  static bool forcePointer = false;

  /// Opacity of the live HUD surface (0–1). Hosts set this via [configure].
  static double hudOpacity = 0.62;

  /// Ghost finger + live step captions during [UiFlowPace.follow].
  ///
  /// Defaults to true. Fast pace always skips the overlay regardless of
  /// this flag, so CI / gate runs stay overhead-free. Demo always shows the
  /// tap indicator. The live HUD can flip this mid-run; [configure] sets the
  /// value restored by [resetGhostFinger].
  static final ValueNotifier<bool> showGhostFinger = ValueNotifier(true);

  static bool _defaultShowGhostFinger = true;

  /// True when Follow (toggle on) or Demo should paint the ghost finger.
  static bool get ghostFingerActive =>
      isDemo || (pace.value == UiFlowPace.follow && showGhostFinger.value);

  /// When true and pace is Demo, a finished flow restarts from the first step.
  ///
  /// Hosts set this before launching a run (`UiFlowConfig.demoLoop = true`).
  /// Ignored for Follow and Fast. Stop ends the loop.
  static bool demoLoop = false;

  /// Lower-third narration text while a Demo step is running; null otherwise.
  static final ValueNotifier<String?> demoNarration = ValueNotifier(null);

  /// Leaves Fanny flow (and Developer when needed) before the HUD appears.
  /// Portal should use Routemaster; the app can use [Navigator.pop].
  static Future<void> Function(BuildContext context)? leaveRunnerShell;

  /// Navigate to Home and clear transient UI (panels) between batch UI flows.
  /// Must not depend on Fanny still being on the stack.
  static Future<void> Function()? resetToHome;

  /// Opens Fanny flow again after the HUD is dismissed.
  static void Function(BuildContext context)? reopenFannyFlow;

  /// Seed for the next flow runs' `$random.*` values.
  ///
  /// Null draws a fresh seed for each run. A run that passes its own seed
  /// uses that seed instead. The seed that was used is written on the run
  /// report.
  static int? randomSeed;

  /// Hands a finished run to the host as a file (Cucumber Messages NDJSON).
  ///
  /// Fanny builds the bytes and never touches the filesystem: the host
  /// writes, shares or uploads them. When null, the HUD's export button
  /// and the Run All export are hidden.
  static Future<void> Function(String fileName, Uint8List bytes)? exportRunFile;

  /// Applies host defaults. [flowFolders] replaces [FannyAssets.prefixes]
  /// (including package paths like `packages/oz_checkout/flows/`).
  static void configure({
    UiFlowPace? pace,
    Duration? waitTimeout,
    bool? retryTapIfNoChange,
    bool? forcePointer,
    bool? captureAppLogs,
    bool? failOnAppError,
    double? hudOpacity,
    bool? showGhostFinger,
    bool? demoLoop,
    int? randomSeed,
    Iterable<String>? flowFolders,
    Future<void> Function(BuildContext context)? leaveRunnerShell,
    Future<void> Function()? resetToHome,
    void Function(BuildContext context)? reopenFannyFlow,
    Future<void> Function(String fileName, Uint8List bytes)? exportRunFile,
  }) {
    if (pace != null) {
      _defaultPace = pace;
      UiFlowConfig.pace.value = pace;
    }
    if (waitTimeout != null) {
      UiFlowConfig.waitTimeout = waitTimeout;
    }
    if (retryTapIfNoChange != null) {
      UiFlowConfig.retryTapIfNoChange = retryTapIfNoChange;
    }
    if (forcePointer != null) {
      UiFlowConfig.forcePointer = forcePointer;
    }
    if (captureAppLogs != null) {
      UiFlowConfig.captureAppLogs = captureAppLogs;
    }
    if (failOnAppError != null) {
      UiFlowConfig.failOnAppError = failOnAppError;
    }
    if (hudOpacity != null) {
      UiFlowConfig.hudOpacity = hudOpacity.clamp(0.0, 1.0);
    }
    if (showGhostFinger != null) {
      _defaultShowGhostFinger = showGhostFinger;
      UiFlowConfig.showGhostFinger.value = showGhostFinger;
    }
    if (demoLoop != null) {
      UiFlowConfig.demoLoop = demoLoop;
    }
    if (randomSeed != null) {
      UiFlowConfig.randomSeed = randomSeed;
    }
    if (flowFolders != null) {
      FannyAssets.setPrefixes(flowFolders);
    }
    if (leaveRunnerShell != null) {
      UiFlowConfig.leaveRunnerShell = leaveRunnerShell;
    }
    if (resetToHome != null) {
      UiFlowConfig.resetToHome = resetToHome;
    }
    if (reopenFannyFlow != null) {
      UiFlowConfig.reopenFannyFlow = reopenFannyFlow;
    }
    if (exportRunFile != null) {
      UiFlowConfig.exportRunFile = exportRunFile;
    }
  }

  /// Restores the pace last passed to [configure] (or Fast by default).
  static void resetPace() {
    pace.value = _defaultPace;
  }

  /// Restores [showGhostFinger] last passed to [configure] (or true).
  static void resetGhostFinger() {
    showGhostFinger.value = _defaultShowGhostFinger;
  }

  /// Clears Demo narration and loop flag after a HUD session.
  static void resetDemoRunOptions() {
    demoNarration.value = null;
    demoLoop = false;
  }
}

extension FlowDefinitionUiX on FlowDefinition {
  /// True for live UI flows (`layer: ui`), with a steps fallback for safety.
  bool get isUiFlow =>
      layer == FlowLayer.ui ||
      steps.any((step) => step.action.startsWith('ui.'));
}
