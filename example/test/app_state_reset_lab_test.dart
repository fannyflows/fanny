import 'package:flutter_test/flutter_test.dart';
import 'package:fanny_example/app/app_state.dart';

void main() {
  tearDown(() {
    AppState.reset();
    AppState.labBrokenLayout.value = false;
    AppState.labFlakySync.value = false;
    AppState.labOffline.value = false;
    AppState.labHostCatalog.value = true;
  });

  test('AppState.reset clears automation-lab fault switches', () {
    AppState.labBrokenLayout.value = true;
    AppState.labFlakySync.value = true;
    AppState.labOffline.value = true;
    AppState.labHostCatalog.value = false;

    AppState.reset();

    expect(AppState.labBrokenLayout.value, isFalse);
    expect(AppState.labFlakySync.value, isFalse);
    expect(AppState.labOffline.value, isFalse);
    // Host catalog stays available for Automations; reset does not hide it.
    expect(AppState.labHostCatalog.value, isTrue);
  });
}
