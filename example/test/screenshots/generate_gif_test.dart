@TestOn('vm')
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:fanny_example/app/app.dart';
import 'package:fanny_example/app/app_state.dart';
import 'package:fanny_example/features/demo/demo_launch_feedback.dart';
import 'package:fanny_example/features/demo/demo_start.dart';
import 'package:fanny_example/main.dart';

const _captureKey = ValueKey<String>('demoGifCaptureBoundary');
const _logical = Size(390, 844);
const _pixelRatio = 1.0;

/// pub.dev / README GIF hard ceiling (bytes).
const _maxGifBytes = 4 * 1024 * 1024;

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
    'generate demo GIF from a Demo-pace guided_tour run',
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

      final host = tester.element(find.byType(Scaffold).first);
      unawaited(UiFlowLauncher.launch(context: host, flow: tour!));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(UiFlowLauncher.isActive, isTrue);
      expect(UiFlowConfig.pace.value, UiFlowPace.demo);

      final frames = <Uint8List>[];
      final clock = Stopwatch()..start();
      // Demo dwells between actions; sample ~3 fps for ~18s of tour.
      while (clock.elapsed < const Duration(seconds: 18) &&
          frames.length < 54) {
        await tester.pump(const Duration(milliseconds: 320));
        frames.add(await _capture(tester));
        if (!UiFlowLauncher.isActive) break;
      }

      expect(frames, isNotEmpty, reason: 'expected at least one GIF frame');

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
          frames,
          targetWidth: 360,
          delayCs: 12,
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
          '${frames.length} frames)',
        );
      });
    },
    timeout: const Timeout(Duration(minutes: 8)),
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
Future<Uint8List> _encodeGifUnderLimit(
  List<Uint8List> frames, {
  required int targetWidth,
  required int delayCs,
}) async {
  var width = targetWidth;
  var colors = 96;
  var sampled = frames;
  Uint8List? best;

  for (var attempt = 0; attempt < 6; attempt++) {
    final encoded = _encodeGifDart(
      sampled,
      targetWidth: width,
      delayCs: delayCs,
      numColors: colors,
    );
    final optimized = await _optimizeWithFfmpegGifsicle(
      encoded,
      delayCs: delayCs,
    );
    final candidate = optimized.length < encoded.length ? optimized : encoded;
    best = candidate;
    if (candidate.length < _maxGifBytes) {
      return candidate;
    }
    // Too large: drop frames, shrink width, cut palette.
    if (sampled.length > 24) {
      sampled = [
        for (var i = 0; i < sampled.length; i += 2) sampled[i],
      ];
    }
    if (width > 280) width -= 40;
    if (colors > 48) colors -= 16;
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
      'fps=$fps,scale=360:-1:flags=lanczos,palettegen=max_colors=96:stats_mode=diff',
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
      'fps=$fps,scale=360:-1:flags=lanczos[x];[x][1:v]paletteuse=dither=bayer:bayer_scale=3',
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
