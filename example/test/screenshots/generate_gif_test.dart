@TestOn('vm')
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:fanny_example/app/app.dart';
import 'package:fanny_example/app/app_navigator.dart';
import 'package:fanny_example/app/app_state.dart';
import 'package:fanny_example/features/demo/demo_launch_feedback.dart';
import 'package:fanny_example/features/demo/demo_start.dart';
import 'package:fanny_example/main.dart';

const _captureKey = ValueKey<String>('demoGifCaptureBoundary');
const _logical = Size(390, 844);
const _pixelRatio = 1.0;

/// pub.dev / README GIF hard ceiling (bytes).
const _maxGifBytes = 4 * 1024 * 1024;

/// Fake-clock gap between captured frames while the tour runs.
const _sampleEvery = Duration(milliseconds: 120);

/// Wall-clock ceiling so a hung Demo run cannot wedge the harness forever.
const _captureBudget = Duration(minutes: 3);

/// Keep encode memory bounded; even-sample across the full tour later.
const _maxRawFrames = 200;

/// Target frame count after even subsample (size vs readability).
const _encodeFrameTarget = 64;

/// Roboto faces under the Flutter SDK material_fonts cache.
const _robotoFiles = <String>[
  'Roboto-Thin.ttf',
  'Roboto-Light.ttf',
  'Roboto-Regular.ttf',
  'Roboto-Medium.ttf',
  'Roboto-Bold.ttf',
  'Roboto-Black.ttf',
  'Roboto-ThinItalic.ttf',
  'Roboto-LightItalic.ttf',
  'Roboto-Italic.ttf',
  'Roboto-MediumItalic.ttf',
  'Roboto-BoldItalic.ttf',
  'Roboto-BlackItalic.ttf',
];

String _flutterRoot() {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final which = Process.runSync('which', ['flutter']);
  final bin = which.stdout.toString().trim();
  if (bin.isEmpty) {
    throw StateError('FLUTTER_ROOT unset and `which flutter` failed');
  }
  return File(bin).parent.parent.path;
}

/// Loads Roboto (all weights), MaterialIcons, and `monospace` via FontLoader.
Future<void> _loadFonts() async {
  final fonts = '${_flutterRoot()}/bin/cache/artifacts/material_fonts';

  Future<ByteData> fontBytes(String file) async {
    final path = '$fonts/$file';
    final raw = await File(path).readAsBytes();
    if (raw.isEmpty) {
      throw StateError('Font file is empty: $path');
    }
    return ByteData.sublistView(raw);
  }

  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(fontBytes(file));
    }
    await loader.load();
  }

  await loadFamily('Roboto', _robotoFiles);
  await loadFamily('monospace', _robotoFiles);
  await loadFamily('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

Directory _repoRoot() => Directory.current.parent;

/// Picks [maxCount] frames spaced evenly across [items], always keeping the
/// first and last so the GIF still opens on sign-in and ends on tour-complete.
List<T> _evenSample<T>(List<T> items, int maxCount) {
  if (items.length <= maxCount) return List<T>.of(items);
  if (maxCount <= 1) return <T>[items.last];
  final out = <T>[];
  final last = items.length - 1;
  var prev = -1;
  for (var i = 0; i < maxCount; i++) {
    final idx = ((i * last) / (maxCount - 1)).round();
    if (idx == prev) continue;
    out.add(items[idx]);
    prev = idx;
  }
  if (out.isEmpty) return <T>[items.last];
  // Always pin the final tour frame (dashboard / tour-complete).
  out[out.length - 1] = items.last;
  return out;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
    wireFanny();
    await FlowCatalogLoader.load();
    // Named ui.screenshot steps still fire; stub so the fake clock does not
    // wedge on real toImage while we capture the outer RepaintBoundary.
    UiDriver.capturePngOverride =
        ({required double pixelRatio}) async =>
            Uint8List.fromList(List<int>.generate(32, (i) => i));
  });

  setUp(() {
    DemoStartSession.consume();
    DemoLaunchFeedback.reset();
    AppState.reset();
    AppState.darkMode.value = true;
    AppState.labHostCatalog.value = false;
    UiDriver.resume();
    UiFlowConfig.pace.value = UiFlowPace.demo;
    UiFlowConfig.showGhostFinger.value = true;
    UiFlowConfig.demoLoop = false;
    UiFlowConfig.captureFailureScreenshots = false;
    if (UiFlowLauncher.isActive) {
      UiFlowLauncher.dispose();
    }
  });

  tearDown(() {
    if (UiFlowLauncher.isActive) {
      UiFlowLauncher.dispose();
    }
    DemoLaunchFeedback.reset();
    AppState.labHostCatalog.value = true;
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.demoNarration.value = null;
  });

  testWidgets(
    'generate demo GIF from a full Demo-pace guided_tour run',
    (tester) async {
      tester.view.physicalSize = Size(
        _logical.width * _pixelRatio,
        _logical.height * _pixelRatio,
      );
      tester.view.devicePixelRatio = _pixelRatio;
      addTearDown(tester.view.reset);

      // Start signed out so the tour's reset → sign-in is visible with
      // Demo ghost finger and lower-third captions.
      AppState.signedIn.value = false;
      await tester.pumpWidget(
        const RepaintBoundary(
          key: _captureKey,
          child: FannyExampleApp(),
        ),
      );
      await tester.pumpAndSettle();

      final tour = FlowCatalog.byId('guided_tour');
      expect(
        tour,
        isNotNull,
        reason: 'guided_tour flow must be in the catalog',
      );

      // Launch from the navigator Overlay — same tree Start demo / Automations
      // use. Scaffold context leaves the HUD on the wrong overlay and the
      // Demo tour never reaches tour-complete.
      final overlay = appNavigatorKey.currentState?.overlay;
      expect(overlay, isNotNull, reason: 'app navigator Overlay must be ready');
      unawaited(
        UiFlowLauncher.launch(context: overlay!.context, flow: tour!),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(UiFlowLauncher.isActive, isTrue);
      expect(UiFlowConfig.pace.value, UiFlowPace.demo);

      final frames = <Uint8List>[];
      final wall = Stopwatch()..start();
      var sinceSample = Duration.zero;
      const tick = Duration(milliseconds: 40);
      FlowRunnerState? terminal;
      var sawRunning = false;

      // Previous harness stopped after ~18s / 54 frames (login only). Run
      // until guided_tour finishes so the GIF spans sign-in through the
      // final dashboard "tour complete" step. Capture before Fanny reopens
      // (_returnToFanny disposes the cubit on success).
      while (wall.elapsed < _captureBudget) {
        await tester.pump(tick);
        sinceSample += tick;

        final state = UiFlowLauncher.currentState;
        if (state is FlowRunnerStateRunning) {
          sawRunning = true;
        }

        if (state is FlowRunnerStateFlowCompleted ||
            state is FlowRunnerStateError) {
          frames.add(await _capture(tester));
          terminal = state;
          break;
        }

        if (!UiFlowLauncher.isActive && sawRunning) {
          // Success path often disposes between pumps; the archive still
          // holds the finished run. Do not capture after reopen (Fanny page).
          terminal = FlowRunArchive.forFlow('guided_tour');
          break;
        }

        if (sinceSample >= _sampleEvery && UiFlowLauncher.isActive) {
          sinceSample = Duration.zero;
          frames.add(await _capture(tester));
          if (frames.length > _maxRawFrames) {
            final thinned = _evenSample(frames, _maxRawFrames ~/ 2);
            frames
              ..clear()
              ..addAll(thinned);
          }
        }
      }

      expect(
        terminal,
        isA<FlowRunnerStateFlowCompleted>(),
        reason:
            'guided_tour must finish (got ${terminal ?? UiFlowLauncher.currentState})',
      );
      final completed = terminal! as FlowRunnerStateFlowCompleted;
      expect(
        completed.completedSteps.last.outcome,
        StepOutcome.success,
        reason: 'tour-complete step must succeed',
      );
      expect(
        frames.length,
        greaterThanOrEqualTo(12),
        reason: 'expected a full-tour frame strip, got ${frames.length}',
      );

      final encodeFrames = _evenSample(frames, _encodeFrameTarget);

      // Stop the live run before tearing down — dispose alone leaves
      // UiDriver wait-loops scheduling 50ms FakeTimers forever.
      UiFlowConfig.pace.value = UiFlowPace.fast;
      if (find.byTooltip('Stop').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('Stop'));
        await tester.pump();
      }
      for (var i = 0; i < 100 && UiFlowLauncher.isActive; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      if (UiFlowLauncher.isActive) {
        UiFlowLauncher.dispose();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));

      late Uint8List gif;
      await tester.runAsync(() async {
        gif = await _encodeGifUnderLimit(
          encodeFrames,
          targetWidth: 360,
          delayCs: 14,
        );
        expect(
          gif.length,
          lessThan(_maxGifBytes),
          reason: 'demo GIF must stay under 4 MB (got ${gif.length} bytes)',
        );
        final out = File('${_repoRoot().path}/doc/fanny_demo.gif');
        await out.writeAsBytes(gif, flush: true);
        debugPrint(
          'Wrote ${out.path} (${gif.length} bytes, '
          '${encodeFrames.length} encode frames from ${frames.length} raw)',
        );
      });
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

Future<Uint8List> _capture(WidgetTester tester) async {
  final bytes = await tester.runAsync(() async {
    final boundary =
        tester.renderObject(find.byKey(_captureKey)) as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  });
  if (bytes == null || bytes.isEmpty) {
    throw StateError('PNG encode failed');
  }
  return bytes;
}

/// Encodes frames, then shrinks with palettegen + gifsicle when needed.
/// Size pressure drops fps / colors / scale — never trims the tour ends.
Future<Uint8List> _encodeGifUnderLimit(
  List<Uint8List> frames, {
  required int targetWidth,
  required int delayCs,
}) async {
  var width = targetWidth;
  var colors = 96;
  var delay = delayCs;
  var sampled = frames;
  Uint8List? best;

  for (var attempt = 0; attempt < 8; attempt++) {
    final encoded = _encodeGifDart(
      sampled,
      targetWidth: width,
      delayCs: delay,
      numColors: colors,
    );
    final optimized = await _optimizeWithFfmpegGifsicle(
      encoded,
      delayCs: delay,
      targetWidth: width,
      maxColors: colors,
    );
    final candidate = optimized.length < encoded.length ? optimized : encoded;
    best = candidate;
    if (candidate.length < _maxGifBytes) {
      return candidate;
    }
    // Too large: even-thin (keep first+last), shrink width, cut palette,
    // slow the frame delay — do not drop the tour's final screen.
    if (sampled.length > 24) {
      sampled = _evenSample(
        sampled,
        math.max(24, (sampled.length * 2) ~/ 3),
      );
    }
    if (width > 280) width -= 40;
    if (colors > 48) colors -= 16;
    if (delay < 22) delay += 2;
  }

  if (best == null || best.length >= _maxGifBytes) {
    throw StateError(
      'Could not encode guided_tour GIF under $_maxGifBytes bytes '
      '(best=${best?.length})',
    );
  }
  return best;
}

Uint8List _encodeGifDart(
  List<Uint8List> frames, {
  required int targetWidth,
  required int delayCs,
  required int numColors,
}) {
  final encoder = img.GifEncoder(
    delay: delayCs,
    repeat: 0,
    numColors: numColors,
    samplingFactor: 12,
    dither: img.DitherKernel.none,
  );
  for (final raw in frames) {
    final decoded = img.decodePng(raw);
    if (decoded == null) continue;
    var frame = decoded;
    if (frame.width > targetWidth) {
      frame = img.copyResize(
        frame,
        width: targetWidth,
        interpolation: img.Interpolation.average,
      );
    }
    encoder.addFrame(frame, duration: delayCs);
  }
  final out = encoder.finish();
  if (out == null || out.isEmpty) {
    throw StateError('GifEncoder.finish returned empty');
  }
  return out;
}

/// Optional second pass: ffmpeg palette + gifsicle -O3 --lossy.
Future<Uint8List> _optimizeWithFfmpegGifsicle(
  Uint8List gif, {
  required int delayCs,
  required int targetWidth,
  required int maxColors,
}) async {
  final tmp = await Directory.systemTemp.createTemp('fanny_gif_');
  try {
    final input = File('${tmp.path}/in.gif');
    final palette = File('${tmp.path}/palette.png');
    final ffmpegOut = File('${tmp.path}/ffmpeg.gif');
    final finalOut = File('${tmp.path}/out.gif');
    await input.writeAsBytes(gif, flush: true);

    final fps = (100 / delayCs).clamp(2, 12).toStringAsFixed(2);
    final paletteRun = await Process.run('ffmpeg', [
      '-y',
      '-i',
      input.path,
      '-vf',
      'fps=$fps,scale=$targetWidth:-1:flags=lanczos,'
          'palettegen=max_colors=$maxColors:stats_mode=diff',
      palette.path,
    ]);
    if (paletteRun.exitCode != 0 || !palette.existsSync()) {
      return gif;
    }

    final encodeRun = await Process.run('ffmpeg', [
      '-y',
      '-i',
      input.path,
      '-i',
      palette.path,
      '-lavfi',
      'fps=$fps,scale=$targetWidth:-1:flags=lanczos[x];'
          '[x][1:v]paletteuse=dither=bayer:bayer_scale=3',
      ffmpegOut.path,
    ]);
    if (encodeRun.exitCode != 0 || !ffmpegOut.existsSync()) {
      return gif;
    }

    final gifsicle = await Process.run('gifsicle', [
      '-O3',
      '--lossy=40',
      '-o',
      finalOut.path,
      ffmpegOut.path,
    ]);
    if (gifsicle.exitCode != 0 || !finalOut.existsSync()) {
      return await ffmpegOut.readAsBytes();
    }
    return await finalOut.readAsBytes();
  } catch (_) {
    return gif;
  } finally {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  }
}
