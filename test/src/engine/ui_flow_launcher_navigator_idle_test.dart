import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';

void main() {
  testWidgets('navigator idle wait returns when endOfFrame never settles', (
    tester,
  ) async {
    UiFlowConfig.pace.value = UiFlowPace.follow;

    // Keep scheduling frames so bare endOfFrame waiters never see an
    // idle pipeline. Timed frame waits must still return.
    tester.binding.addPersistentFrameCallback((_) {
      SchedulerBinding.instance.scheduleFrame();
    });

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();

    var finished = false;
    Object? error;
    unawaited(
      UiFlowLauncher.debugWaitForNavigatorIdle().then(
        (_) => finished = true,
        onError: (Object e, StackTrace _) {
          error = e;
          finished = true;
        },
      ),
    );

    for (var i = 0; i < 80 && !finished; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(error, isNull);
    expect(
      finished,
      isTrue,
      reason: 'timed navigator idle must not hang on a wedged endOfFrame',
    );
  });
}
