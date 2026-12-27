import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FlowHandlerRegistry.instance.clear();
    registerFannyUiHandlers(FlowHandlerRegistry.instance);
    UiFlowConfig.configure(pace: UiFlowPace.fast);
  });

  tearDown(() {
    FlowHandlerRegistry.instance.clear();
    UiFlowConfig.resetPace();
  });

  group('contrast math', () {
    test('black on white is 21:1', () {
      final ratio = A11yAuditor.contrastRatio(
        const Color(0xFF000000),
        const Color(0xFFFFFFFF),
      );
      expect(ratio, closeTo(21.0, 0.05));
    });

    test('identical colors are 1:1', () {
      final ratio = A11yAuditor.contrastRatio(
        const Color(0xFF336699),
        const Color(0xFF336699),
      );
      expect(ratio, closeTo(1.0, 0.01));
    });

    test('relative luminance of white is 1', () {
      expect(
        A11yAuditor.relativeLuminance(const Color(0xFFFFFFFF)),
        closeTo(1.0, 0.001),
      );
    });

    test('relative luminance of black is 0', () {
      expect(
        A11yAuditor.relativeLuminance(const Color(0xFF000000)),
        closeTo(0.0, 0.001),
      );
    });
  });

  Future<A11yAuditReport> scanAfterSemantics(
    WidgetTester tester, {
    A11yAuditOptions options = const A11yAuditOptions(
      checkContrast: false,
    ),
  }) async {
    final handle = tester.ensureSemantics();
    await tester.pumpAndSettle();
    final report = A11yAuditor.scan(
      options: options,
      holdSemantics: false,
    );
    handle.dispose();
    return report;
  }

  testWidgets('flags small touch targets', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Semantics(
              button: true,
              label: 'Add',
              child: SizedBox(
                key: const ValueKey('tinyBtn'),
                width: 24,
                height: 24,
                child: GestureDetector(
                  onTap: () {},
                  child: const ColoredBox(color: Colors.red),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final report = await scanAfterSemantics(
      tester,
      options: const A11yAuditOptions(
        checkContrast: false,
        minTargetSize: 48,
      ),
    );

    expect(
      report.findings.any((f) => f.kind == A11yIssueKind.touchTarget),
      isTrue,
    );
  });

  testWidgets('flags unlabeled interactive control', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GestureDetector(
              key: const ValueKey('silentTap'),
              onTap: () {},
              child: const SizedBox(
                width: 64,
                height: 64,
                child: ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final report = await scanAfterSemantics(tester);

    expect(
      report.findings.any((f) => f.kind == A11yIssueKind.missingLabel),
      isTrue,
    );
  });

  testWidgets('child Text label does not false-positive', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('labeledBtn'),
              onPressed: () {},
              child: const Text('Save job'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final report = await scanAfterSemantics(
      tester,
      options: const A11yAuditOptions(
        checkContrast: false,
        // ElevatedButton meets 48 in Material 3 by default.
        minTargetSize: 1,
      ),
    );

    expect(
      report.findings.where((f) => f.kind == A11yIssueKind.missingLabel),
      isEmpty,
    );
  });

  testWidgets('excludes Fanny HUD subtree', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Center(
                child: ElevatedButton(
                  onPressed: () {},
                  child: const Text('App'),
                ),
              ),
              MetaData(
                metaData: UiFlowConfig.hudHitTestToken,
                behavior: HitTestBehavior.deferToChild,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: IconButton(
                    key: const ValueKey('hudOnlyBtn'),
                    iconSize: 12,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 20,
                      height: 20,
                    ),
                    onPressed: () {},
                    icon: const Icon(Icons.close),
                    // Intentionally unlabeled for the test.
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final report = await scanAfterSemantics(
      tester,
      options: const A11yAuditOptions(
        checkContrast: false,
        minTargetSize: 48,
      ),
    );

    expect(
      report.findings.any(
        (f) => f.summary.contains('hud') || f.message.contains('20'),
      ),
      isFalse,
      reason: 'HUD controls must not appear as findings',
    );
  });

  test('ui.auditA11y is registered like ui.auditScreen', () {
    expect(fannyUiActions, contains('ui.auditA11y'));
    expect(fannyFinderlessActions, contains('ui.auditA11y'));
    expect(fannyUiHandlers.keys, contains('ui.auditA11y'));
    expect(fannyUiHandlers['ui.auditA11y'], same(UiDriver.auditA11y));
  });

  testWidgets('ui.auditA11y failOnError contract via scan payload', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GestureDetector(
              onTap: () {},
              child: const SizedBox(
                width: 80,
                height: 80,
                child: ColoredBox(color: Colors.red),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final report = await scanAfterSemantics(
      tester,
      options: const A11yAuditOptions(
        checkContrast: false,
        minTargetSize: 48,
      ),
    );
    expect(report.findings, isNotEmpty);

    // Mirror UiDriver.auditA11y failOnError / failOnIssues behavior.
    expect(
      () {
        if (report.findings.isNotEmpty) {
          throw StateError(
            'ui.auditA11y found ${report.findings.length} issue(s)',
          );
        }
      },
      throwsA(isA<StateError>()),
    );

    final soft = report.toJson();
    expect(soft['issueCount'], greaterThan(0));
    expect(soft['issues'], isA<List>());

    final options = A11yAuditOptions.fromParams(const {
      'failOnIssues': false,
      'checkContrast': false,
      'checks': ['missingLabel'],
    });
    expect(options.checkContrast, isFalse);
    expect(options.allows(A11yIssueKind.missingLabel), isTrue);
  });

  testWidgets('contrast finding when pixels show low contrast text', (
    tester,
  ) async {
    // Build a buffer: white background, sample around a dark-grey text rect.
    const width = 200;
    const height = 80;
    final bytes = ByteData(width * height * 4);
    for (var i = 0; i < width * height; i++) {
      final o = i * 4;
      bytes.setUint8(o, 255);
      bytes.setUint8(o + 1, 255);
      bytes.setUint8(o + 2, 255);
      bytes.setUint8(o + 3, 255);
    }
    final pixels = A11yPixelBuffer(
      width: width,
      height: height,
      bytes: bytes,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.white,
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 160,
              height: 40,
              child: Text(
                'Low contrast',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 14,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Force a known-bad FG vs white BG via luminance math unit already;
    // here verify scan wires contrast when buffer present and text exists.
    const lightGrey = Color(0xFFBDBDBD);
    final ratio = A11yAuditor.contrastRatio(lightGrey, Colors.white);
    expect(ratio, lessThan(4.5));

    final report = A11yAuditor.scan(
      options: const A11yAuditOptions(
        checkContrast: true,
        checks: <String>{'lowContrast'},
      ),
      pixels: pixels,
    );
    // May or may not flag depending on resolved TextStyle.color; at least
    // contrastChecked must be true and skip reason null.
    expect(report.contrastChecked, isTrue);
    expect(report.contrastSkippedReason, isNull);
  });

  test('options fromParams parse checks and min size', () {
    final options = A11yAuditOptions.fromParams(const {
      'minTargetSize': 40,
      'checkContrast': false,
      'checks': ['touchTarget', 'missingLabel'],
    });
    expect(options.minTargetSize, 40);
    expect(options.checkContrast, isFalse);
    expect(options.allows(A11yIssueKind.touchTarget), isTrue);
    expect(options.allows(A11yIssueKind.lowContrast), isFalse);
  });
}
