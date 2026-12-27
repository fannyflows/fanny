import 'dart:convert';
import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _flow = FlowDefinition(
  id: 'shot',
  name: 'Shot flow',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'back',
      name: 'Back',
      action: 'ui.back',
      params: {},
    ),
  ],
);

const _completed = FlowRunnerState.flowCompleted(
  flow: _flow,
  completedSteps: [
    StepResult(
      rawResult: {'status': 'ok'},
      extracted: {},
    ),
  ],
);

void main() {
  tearDown(() {
    FannyNamedScreenshots.clear();
    UiFlowConfig.exportRunFile = null;
  });

  testWidgets('Export menu hides Screenshots when the store is empty', (
    tester,
  ) async {
    UiFlowConfig.exportRunFile = (fileName, bytes) async {};

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FlowExecutionPanel(
            flow: _flow,
            state: _completed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Screenshots'), findsNothing);
  });

  testWidgets('Export Screenshots writes manifest and PNGs via host hook', (
    tester,
  ) async {
    final exported = <String, Uint8List>{};
    UiFlowConfig.exportRunFile = (fileName, bytes) async {
      exported[fileName] = bytes;
    };
    FannyNamedScreenshots.put(
      FannyNamedScreenshot(
        name: 'board-overview',
        caption: 'Kanban board',
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      ),
    );

    // Compact width: Export collapses into one menu (avoids header overflow).
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FlowExecutionPanel(
            flow: _flow,
            state: _completed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Export / Copy'));
    await tester.pumpAndSettle();
    expect(find.text('Screenshots'), findsOneWidget);
    await tester.tap(find.text('Screenshots'));
    await tester.pumpAndSettle();

    expect(
      exported.keys,
      containsAll(['fanny-screenshots.json', 'board-overview.png']),
    );
    expect(exported['board-overview.png'], [1, 2, 3, 4]);
    final manifest = jsonDecode(
      utf8.decode(exported['fanny-screenshots.json']!),
    ) as List<dynamic>;
    expect(manifest, [
      {
        'name': 'board-overview',
        'caption': 'Kanban board',
        'fileName': 'board-overview.png',
      },
    ]);
  });
}
