import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Phone-like logical size used for README stills and the demo GIF.
const screenshotLogicalSize = Size(390, 844);

/// Device pixel ratio for still PNGs.
const screenshotPixelRatio = 1.0;

/// Resolves the Flutter SDK root (fonts live under it).
String flutterSdkRoot() {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final which = Process.runSync('which', ['flutter']);
  final bin = which.stdout.toString().trim();
  if (bin.isEmpty) {
    throw StateError('FLUTTER_ROOT unset and `which flutter` failed');
  }
  return File(bin).parent.parent.path;
}

/// Roboto faces shipped under the Flutter SDK material_fonts cache.
const screenshotRobotoFiles = <String>[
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

/// Loads Roboto (all weights), MaterialIcons, and a `monospace` family so
/// widget-test captures are not Ahem tofu. Uses one [FontLoader] per family.
///
/// Resolves fonts from `$FLUTTER_ROOT/bin/cache/artifacts/material_fonts`
/// (works locally and under `subosito/flutter-action` in CI).
Future<void> loadScreenshotFonts() async {
  final fonts =
      '${flutterSdkRoot()}/bin/cache/artifacts/material_fonts';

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

  await loadFamily('Roboto', screenshotRobotoFiles);
  // Field desk + Fanny chrome use fontFamily: 'monospace' for labels/code.
  // Reuse Roboto faces under that family name so CI stays self-contained.
  await loadFamily('monospace', screenshotRobotoFiles);
  await loadFamily('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

/// Package root when running `flutter test` from the fanny package.
Directory packageRoot() => Directory.current;

/// `doc/images` under the package root (created on demand).
Directory imagesDir() {
  final dir = Directory('${packageRoot().path}/doc/images');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

/// Dark Field-desk-like underlay so HUD chrome reads against a real app surface.
Widget fieldDeskUnderlay({
  Widget? child,
  String title = 'Field desk',
  String subtitle = 'Open · Done',
}) {
  return ColoredBox(
    color: const Color(0xFF121212),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: Color(0xFF1A1A1A),
              border: Border(
                bottom: BorderSide(color: Color(0xFF2A2A2A)),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Fd',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                      fontFamily: 'Roboto',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Color(0xFFF5F5F5),
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                          fontFamily: 'Roboto',
                        ),
                      ),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Color(0xFFA3A3A3),
                          fontSize: 12,
                          fontFamily: 'Roboto',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: child ??
                  ListView(
                    children: const [
                      _DeskCard(
                        title: 'Boiler service',
                        subtitle: 'Oak St · Open',
                      ),
                      SizedBox(height: 10),
                      _DeskCard(
                        title: 'Gutter check',
                        subtitle: 'Pine Ave · Open',
                      ),
                      SizedBox(height: 10),
                      _DeskCard(
                        title: 'Filter swap',
                        subtitle: 'Elm Rd · Done',
                        muted: true,
                      ),
                    ],
                  ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _DeskCard extends StatelessWidget {
  const _DeskCard({
    required this.title,
    required this.subtitle,
    this.muted = false,
  });

  final String title;
  final String subtitle;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1F1F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2E2E2E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: muted ? const Color(0xFFA3A3A3) : const Color(0xFFF5F5F5),
              fontWeight: FontWeight.w600,
              fontSize: 14,
              fontFamily: 'Roboto',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              color: Color(0xFF737373),
              fontSize: 12,
              fontFamily: 'Roboto',
            ),
          ),
        ],
      ),
    );
  }
}

/// Key on the outer [RepaintBoundary] used for full-frame captures.
const captureBoundaryKey = ValueKey<String>('screenshotCaptureBoundary');

/// Configures the test view for phone screenshots.
void prepareScreenshotView(
  WidgetTester tester, {
  Size size = screenshotLogicalSize,
  double pixelRatio = screenshotPixelRatio,
}) {
  tester.view.physicalSize = Size(
    size.width * pixelRatio,
    size.height * pixelRatio,
  );
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
}

/// Captures the widget under [captureBoundaryKey] as PNG bytes.
///
/// Uses [WidgetTester.runAsync] so `toImage` can complete under the test
/// binding's fake async clock.
Future<Uint8List> capturePng(WidgetTester tester) async {
  await tester.pump();
  final bytes = await tester.runAsync(() async {
    // Let the rasterizer settle before asking for pixels.
    await Future<void>.delayed(Duration.zero);
    final boundary = tester.renderObject(
      find.byKey(captureBoundaryKey),
    ) as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  });
  if (bytes == null || bytes.isEmpty) {
    throw StateError('Failed to encode screenshot PNG');
  }
  return bytes;
}

/// Solid-color PNG without touching the scene (avoids `toImage` in tests).
Uint8List solidPng(
  Color color, {
  required int width,
  required int height,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(
    image,
    color: img.ColorRgba8(
      (color.r * 255).round().clamp(0, 255),
      (color.g * 255).round().clamp(0, 255),
      (color.b * 255).round().clamp(0, 255),
      255,
    ),
  );
  return Uint8List.fromList(img.encodePng(image));
}

/// Fractional crop of a full-frame capture (0–1, inclusive of [left]/[top]).
class ShotCrop {
  const ShotCrop({
    this.left = 0,
    this.top = 0,
    this.right = 1,
    this.bottom = 1,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  /// Live HUD chrome near the bottom of the phone frame.
  static const hudBar = ShotCrop(top: 0.78);

  /// HUD with the in-card Tools panel open.
  static const hudTools = ShotCrop(top: 0.52);

  /// HUD with the More-actions menu open.
  static const hudMore = ShotCrop(top: 0.58);

  /// Accessibility X-Ray overlay panel.
  static const a11yXray = ShotCrop(top: 0.38);

  /// Finder inspector panel + target control.
  static const finder = ShotCrop(top: 0.28);

  /// Time Machine overlay.
  static const timeMachine = ShotCrop(top: 0.42);

  /// View results header + step list (drop empty mid-frame).
  static const viewResults = ShotCrop(bottom: 0.42);

  /// Export / Copy popup on View results.
  static const cucumberExport = ShotCrop(bottom: 0.36);

  /// Selector-repair detail (content is top-weighted).
  static const selectorRepair = ShotCrop(bottom: 0.58);

  /// Flow catalog fills the frame; mild bottom trim only.
  static const flowCatalog = ShotCrop(bottom: 0.96);
}

/// Writes [pngBytes] to `doc/images/[name].png`.
///
/// Optionally crops to [crop], then downscales to [maxWidth] and PNG-compresses
/// so README stills stay small. Disk I/O and `package:image` work must run
/// inside [WidgetTester.runAsync].
Future<File> writePng(
  WidgetTester tester,
  String name,
  Uint8List pngBytes, {
  ShotCrop? crop,
  int maxWidth = 360,
}) async {
  if (pngBytes.isEmpty) {
    throw StateError('Refusing to write empty PNG for $name');
  }
  final file = File('${imagesDir().path}/$name.png');
  await tester.runAsync(() async {
    var image = img.decodePng(pngBytes);
    if (image == null) {
      throw StateError('Failed to decode PNG for $name');
    }
    if (crop != null) {
      final x = (crop.left * image.width).round().clamp(0, image.width - 1);
      final y = (crop.top * image.height).round().clamp(0, image.height - 1);
      final x2 = (crop.right * image.width).round().clamp(x + 1, image.width);
      final y2 =
          (crop.bottom * image.height).round().clamp(y + 1, image.height);
      image = img.copyCrop(
        image,
        x: x,
        y: y,
        width: x2 - x,
        height: y2 - y,
      );
    }
    if (image.width > maxWidth) {
      image = img.copyResize(
        image,
        width: maxWidth,
        interpolation: img.Interpolation.average,
      );
    }
    final out = img.encodePng(image, level: 9);
    await file.writeAsBytes(out, flush: true);
  });
  return file;
}

/// Encodes [frames] as an animated GIF (delay in 1/100s of a second).
Uint8List encodeDemoGif(
  List<Uint8List> frames, {
  int targetWidth = 400,
  int delayCs = 18,
  int numColors = 128,
}) {
  if (frames.isEmpty) {
    throw ArgumentError('Need at least one frame to encode a GIF');
  }
  final encoder = img.GifEncoder(
    delay: delayCs,
    repeat: 0,
    numColors: numColors,
    samplingFactor: 10,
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

/// Writes the demo GIF next to the pubspec `screenshots:` entry.
///
/// Disk I/O must run inside [WidgetTester.runAsync].
Future<File> writeDemoGif(WidgetTester tester, Uint8List gifBytes) async {
  final file = File('${packageRoot().path}/doc/fanny_demo.gif');
  await tester.runAsync(() => file.writeAsBytes(gifBytes, flush: true));
  return file;
}
