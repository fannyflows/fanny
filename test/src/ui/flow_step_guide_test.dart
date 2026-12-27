import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

const _flow = FlowDefinition(
  id: 'sign_in',
  name: 'Sign in as ada',
  description: 'Use the password hunter2-secret',
  layer: FlowLayer.ui,
  steps: [
    FlowStep(
      id: 'email',
      name: 'Type hunter2-secret',
      action: 'ui.enterText',
      params: {},
    ),
    FlowStep(id: 'submit', name: 'Tap Sign in', action: 'ui.tap', params: {}),
  ],
);

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAE'
  'hQGAhKmMIQAAAABJRU5ErkJggg==',
);

final _run = FlowRunnerState.flowCompleted(
  flow: _flow,
  completedSteps: [
    StepResult(
      rawResult: const {},
      extracted: const {},
      screenshot: _png,
      targetRect: const {
        'left': 10,
        'top': 20,
        'width': 40,
        'height': 16,
        'screenWidth': 100,
        'screenHeight': 200,
      },
    ),
    const StepResult(
      rawResult: {},
      extracted: {},
      outcome: StepOutcome.failed,
      errorMessage: 'hunter2-secret was rejected',
    ),
  ],
);

void main() {
  setUp(() {
    FannySecrets.clear();
    FannySecrets.register('hunter2-secret');
  });
  tearDown(FannySecrets.clear);

  test('markdown guide lists each step and embeds the screenshot', () {
    final guide = FlowStepGuide.markdownForRun(_flow, _run);
    expect(guide, isNotNull);
    expect(guide, contains('# Sign in as ada'));
    expect(guide, contains('## 1. Type ***'));
    expect(guide, contains('ui.enterText · success'));
    expect(guide, contains('data:image/png;base64,'));
    expect(guide, contains(base64Encode(_png)));
    expect(guide, contains('Target: left 10, top 20, 40×16'));
    expect(guide, contains('## 2. Tap Sign in'));
    expect(guide, contains('ui.tap · failed'));
  });

  test('html guide is self-contained and highlights the target', () {
    final guide = FlowStepGuide.htmlForRun(_flow, _run);
    expect(guide, isNotNull);
    expect(guide, contains('<!DOCTYPE html>'));
    expect(guide, contains('data:image/png;base64,${base64Encode(_png)}'));
    expect(guide, isNot(contains('http')));
    expect(guide, contains('class="target"'));
    expect(guide, contains('left:10.00%'));
    expect(guide, contains('top:10.00%'));
    expect(guide, contains('width:40.00%'));
    expect(guide, contains('height:8.00%'));
    expect(FlowStepGuide.pngSize(Uint8List.fromList(_png)), (
      width: 1,
      height: 1,
    ));
  });

  test('html highlight falls back to the PNG size', () {
    final run = FlowRunnerState.flowCompleted(
      flow: _flow,
      completedSteps: [
        StepResult(
          rawResult: const {},
          extracted: const {},
          screenshot: _png,
          targetRect: const {'left': 0, 'top': 0, 'width': 1, 'height': 1},
        ),
      ],
    );
    final guide = FlowStepGuide.htmlForRun(_flow, run)!;
    expect(guide, contains('left:0.00%'));
    expect(guide, contains('width:100.00%'));
    expect(guide, contains('height:100.00%'));
  });

  test('html guide omits the highlight when bounds are missing', () {
    final run = FlowRunnerState.flowCompleted(
      flow: _flow,
      completedSteps: [
        StepResult(rawResult: const {}, extracted: const {}, screenshot: _png),
      ],
    );
    final guide = FlowStepGuide.htmlForRun(_flow, run)!;
    expect(guide, contains('<img '));
    expect(guide, isNot(contains('class="target"')));
  });

  test('guide text masks registered secrets', () {
    final markdown = FlowStepGuide.markdownForRun(_flow, _run)!;
    final html = FlowStepGuide.htmlForRun(_flow, _run)!;
    expect(markdown, isNot(contains('hunter2-secret')));
    expect(html, isNot(contains('hunter2-secret')));
    expect(markdown, contains('***'));
    expect(html, contains('***'));
    expect(markdown, contains(base64Encode(_png)));
  });

  test('idle and in-progress runs do not produce a guide', () {
    expect(
      FlowStepGuide.markdownForRun(_flow, const FlowRunnerState.idle()),
      isNull,
    );
    expect(
      FlowStepGuide.htmlForRun(_flow, const FlowRunnerState.idle()),
      isNull,
    );
    final finished = _run as FlowRunnerStateFlowCompleted;
    final running = FlowRunnerState.running(
      flow: _flow,
      currentStepIndex: 1,
      completedSteps: finished.completedSteps,
    );
    expect(FlowStepGuide.markdownForRun(_flow, running), isNull);
    expect(FlowStepGuide.htmlForRun(_flow, running), isNull);
  });
}
