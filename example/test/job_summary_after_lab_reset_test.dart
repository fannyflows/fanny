@TestOn('vm')
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/fanny.dart';
import 'package:fanny_example/app/app_state.dart';
import 'package:fanny_example/data/job.dart';
import 'package:fanny_example/features/demo/demo_start.dart';
import 'package:fanny_example/features/jobs/job_detail_page.dart';
import 'package:fanny_example/main.dart';

/// Stuck Offline used to survive `app.resetBoard`, so job detail showed
/// `jobError` forever and `job_checklist`'s `wait_summary` timed out after a
/// fast `loader_gone`.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    wireFanny();
    DemoStartSession.consume();
    UiFlowConfig.pace.value = UiFlowPace.fast;
    UiFlowConfig.captureFailureScreenshots = false;
  });

  tearDown(() {
    AppState.reset();
  });

  testWidgets('resetBoard clears offline so job detail shows jobSummary', (
    tester,
  ) async {
    AppState.labOffline.value = true;
    AppState.signedIn.value = true;

    // Same cleanup path as the `app.resetBoard` host action.
    AppState.reset();
    expect(AppState.labOffline.value, isFalse);

    final job = defaultJobs.firstWhere((j) => j.id == 'boiler');
    await tester.pumpWidget(MaterialApp(home: JobDetailPage(job: job)));
    expect(find.byKey(const ValueKey('jobLoader')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('jobError')), findsNothing);
    expect(find.byKey(const ValueKey('jobSummary')), findsOneWidget);
  });
}
