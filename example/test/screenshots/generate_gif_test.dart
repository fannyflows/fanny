@TestOn('vm')
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:io';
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
///
/// Field desk themes default to Roboto and use `monospace` for labels; without
/// these registrations widget tests paint Ahem blocks. Paths come from
/// `$FLUTTER_ROOT/bin/cache/artifacts/material_fonts` (local + CI).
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
  });

  setUp(() {
    DemoStartSession.consume();
    DemoLaunchFeedback.reset();
    AppState.reset();
    AppState.darkMode.value = true;
    AppState.labHostCatalog.value = false;
    UiFlowConfig.pace.value = UiFlowPace.follow;
    UiFlowConfig.showGhostFinger.value = true;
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
  });

  testWidgets(
    'generate demo GIF from a Follow-pace smoke run',
    (tester) async {
      tester.view.physicalSize = Size(
        _logical.width * _pixelRatio,
        _logical.height * _pixelRatio,
      );
      tester.view.devicePixelRatio = _pixelRatio;
      addTearDown(tester.view.reset);

      // Start on login so smoke's reset → sign-in → dashboard is visible
      // with the ghost finger and live HUD captions.
      AppState.signedIn.value = false;
      await tester.pumpWidget(
        const RepaintBoundary(
          key: _captureKey,
          child: FannyExampleApp(),
        ),
      );
      await tester.pumpAndSettle();

      final smoke = FlowCatalog.byId('smoke');
      expect(smoke, isNotNull, reason: 'smoke flow must be in the catalog');

      final host = tester.element(find.byType(Scaffold).first);
      unawaited(UiFlowLauncher.launch(context: host, flow: smoke!));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(UiFlowLauncher.isActive, isTrue);

      final frames = <Uint8List>[];
      final clock = Stopwatch()..start();
      // ~8s of wall time at ~4 fps → short looping GIF.
      while (clock.elapsed < const Duration(seconds: 8) &&
          frames.length < 28) {
        await tester.pump(const Duration(milliseconds: 250));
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
        gif = _encodeGif(frames, targetWidth: 400, delayCs: 20);
        expect(
          gif.length,
          lessThan(600 * 1024),
          reason: 'demo GIF should stay under ~600 KB',
        );
        final out = File('${_repoRoot().path}/doc/fanny_demo.gif');
        await out.writeAsBytes(gif, flush: true);
        debugPrint(
          'Wrote ${out.path} (${(gif.length / 1024).toStringAsFixed(0)} KB, '
          '${frames.length} frames)',
        );
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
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

Uint8List _encodeGif(
  List<Uint8List> frames, {
  required int targetWidth,
  required int delayCs,
}) {
  final encoder = img.GifEncoder(
    delay: delayCs,
    repeat: 0,
    numColors: 96,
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
