import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny_example/features/auth/login_page.dart';
import 'package:fanny_example/features/demo/demo_start.dart';

void main() {
  setUp(() {
    DemoStartSession.reset();
    UiFlowConfig.pace.value = UiFlowPace.follow;
  });

  tearDown(() {
    DemoStartSession.consume();
  });

  testWidgets(
    'wide viewport shows centered Sign In without finish_job.json',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: LoginPage(onSignedIn: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('emailField')), findsOneWidget);
      expect(find.byKey(const ValueKey('passwordField')), findsOneWidget);
      expect(find.byKey(const ValueKey('signInButton')), findsOneWidget);
      expect(find.text('Sign in'), findsWidgets);
      expect(find.text('Field desk'), findsOneWidget);
      expect(find.text('finish_job.json'), findsNothing);
      expect(find.textContaining('app.resetBoard'), findsNothing);
    },
  );
}
