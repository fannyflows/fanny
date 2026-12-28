import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:fanny/src/engine/fanny_secrets.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';

/// Logs and uncaught errors collected while one step's handler runs.
final class FannyStepCaptureSnapshot {
  const FannyStepCaptureSnapshot({
    this.logs = const [],
    this.errors = const [],
  });

  final List<String> logs;
  final List<String> errors;
}

/// Captures `print` / `debugPrint`, [UiFlowConfig.recordAppLog], and
/// uncaught Flutter/Dart errors for the active step.
///
/// Host [FlutterError.onError] and [PlatformDispatcher.onError] handlers
/// stay in the chain and are restored when the step ends.
abstract final class FannyStepCapture {
  static const maxLogs = 200;
  static const maxErrors = 20;
  static const maxChars = 2000;

  static _ActiveCapture? _active;

  /// Whether a step is currently collecting logs and errors.
  static bool get isActive => _active != null;

  /// Starts capture when [UiFlowConfig.captureAppLogs] or
  /// [UiFlowConfig.failOnAppError] is on. Otherwise returns a no-op session.
  static FannyStepCaptureSession start() {
    if (!UiFlowConfig.captureAppLogs && !UiFlowConfig.failOnAppError) {
      return const FannyStepCaptureSession._(null);
    }
    _active?.stop();
    final active = _ActiveCapture()..install();
    _active = active;
    return FannyStepCaptureSession._(active);
  }

  /// Records a host log line into the active step, if capture is on.
  static void recordLog(String message) {
    _active?.addLog(message);
  }

  static void _notePrint(String line) {
    _active?.notePrint(line);
  }
}

/// One step's capture window. [stop] restores host handlers.
final class FannyStepCaptureSession {
  const FannyStepCaptureSession._(this._active);

  final _ActiveCapture? _active;

  /// Runs [body] in a zone that records `print` output for this step.
  Future<T> run<T>(Future<T> Function() body) {
    final active = _active;
    if (active == null) return body();
    return runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          FannyStepCapture._notePrint(line);
          parent.print(zone, line);
        },
      ),
    );
  }

  /// Stops capture and returns masked logs and errors.
  FannyStepCaptureSnapshot stop() {
    final active = _active;
    if (active == null) return const FannyStepCaptureSnapshot();
    if (identical(FannyStepCapture._active, active)) {
      active.stop();
      FannyStepCapture._active = null;
    }
    return active.snapshot();
  }
}

final class _ActiveCapture {
  final List<String> _logs = [];
  final List<String> _errors = [];
  final Map<String, int> _debugPrintLines = {};

  FlutterExceptionHandler? _previousFlutterOnError;
  bool Function(Object error, StackTrace stack)? _previousPlatformOnError;
  DebugPrintCallback? _previousDebugPrint;
  FlutterExceptionHandler? _installedFlutterOnError;
  bool Function(Object error, StackTrace stack)? _installedPlatformOnError;
  DebugPrintCallback? _installedDebugPrint;
  var _stopped = false;

  void install() {
    _previousFlutterOnError = FlutterError.onError;
    _installedFlutterOnError = (details) {
      addError(details.exceptionAsString(), details.stack);
      _previousFlutterOnError?.call(details);
    };
    FlutterError.onError = _installedFlutterOnError;

    _previousPlatformOnError = PlatformDispatcher.instance.onError;
    _installedPlatformOnError = (error, stack) {
      addError(error.toString(), stack);
      final previous = _previousPlatformOnError;
      if (previous != null) return previous(error, stack);
      return false;
    };
    PlatformDispatcher.instance.onError = _installedPlatformOnError;

    _previousDebugPrint = debugPrint;
    _installedDebugPrint = (message, {wrapWidth}) {
      if (message != null) {
        for (final line in message.split('\n')) {
          addLog(line);
          _debugPrintLines[line] = (_debugPrintLines[line] ?? 0) + 1;
        }
      }
      _previousDebugPrint?.call(message, wrapWidth: wrapWidth);
    };
    debugPrint = _installedDebugPrint!;
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    if (identical(FlutterError.onError, _installedFlutterOnError)) {
      FlutterError.onError = _previousFlutterOnError;
    }
    if (identical(
      PlatformDispatcher.instance.onError,
      _installedPlatformOnError,
    )) {
      PlatformDispatcher.instance.onError = _previousPlatformOnError;
    }
    if (identical(debugPrint, _installedDebugPrint) &&
        _previousDebugPrint != null) {
      debugPrint = _previousDebugPrint!;
    }
  }

  void notePrint(String line) {
    final pending = _debugPrintLines[line] ?? 0;
    if (pending > 0) {
      _debugPrintLines[line] = pending - 1;
      return;
    }
    addLog(line);
  }

  void addLog(String message) {
    if (_stopped || _logs.length >= FannyStepCapture.maxLogs) return;
    final trimmed = message.trimRight();
    if (trimmed.isEmpty) return;
    _logs.add(_clip(trimmed));
  }

  void addError(String message, StackTrace? stack) {
    if (_stopped || _errors.length >= FannyStepCapture.maxErrors) return;
    final buffer = StringBuffer(message.trim());
    if (stack != null) {
      final stackText = stack.toString().trim();
      if (stackText.isNotEmpty) {
        buffer
          ..writeln()
          ..write(stackText);
      }
    }
    _errors.add(_clip(buffer.toString()));
  }

  FannyStepCaptureSnapshot snapshot() {
    return FannyStepCaptureSnapshot(
      logs: [for (final line in _logs) FannySecrets.mask(line)],
      errors: [for (final error in _errors) FannySecrets.mask(error)],
    );
  }

  static String _clip(String value) {
    if (value.length <= FannyStepCapture.maxChars) return value;
    return '${value.substring(0, FannyStepCapture.maxChars)}…';
  }
}
