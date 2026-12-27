import 'dart:typed_data';

import 'package:fanny/fanny.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(FannyNamedScreenshots.clear);

  test('put replaces the same name and keeps order otherwise', () {
    final first = FannyNamedScreenshot(
      name: 'board',
      bytes: Uint8List.fromList([1, 2]),
      caption: 'one',
    );
    final second = FannyNamedScreenshot(
      name: 'login',
      bytes: Uint8List.fromList([3]),
    );
    final replaced = FannyNamedScreenshot(
      name: 'board',
      bytes: Uint8List.fromList([9, 9]),
      caption: 'two',
    );

    FannyNamedScreenshots.put(first);
    FannyNamedScreenshots.put(second);
    FannyNamedScreenshots.put(replaced);

    expect(FannyNamedScreenshots.items, hasLength(2));
    expect(FannyNamedScreenshots.items.first.name, 'board');
    expect(FannyNamedScreenshots.items.first.caption, 'two');
    expect(FannyNamedScreenshots.items.first.bytes, [9, 9]);
    expect(FannyNamedScreenshots.byName('login')?.bytes, [3]);
    expect(FannyNamedScreenshots.byName('missing'), isNull);
  });

  test('slugifyName rejects empty stems', () {
    expect(
      () => FannyNamedScreenshot.slugifyName('   '),
      throwsArgumentError,
    );
    expect(
      FannyNamedScreenshot.slugifyName('Board Overview!'),
      'Board-Overview',
    );
    expect(
      FannyNamedScreenshot(
        name: 'Board Overview!',
        bytes: Uint8List(0),
      ).fileName,
      'Board-Overview.png',
    );
  });

  test('clearForNewFlow respects retainAcrossFlows', () {
    FannyNamedScreenshots.put(
      FannyNamedScreenshot(name: 'a', bytes: Uint8List.fromList([1])),
    );
    FannyNamedScreenshots.retainAcrossFlows = true;
    FannyNamedScreenshots.clearForNewFlow();
    expect(FannyNamedScreenshots.isNotEmpty, isTrue);

    FannyNamedScreenshots.retainAcrossFlows = false;
    FannyNamedScreenshots.clearForNewFlow();
    expect(FannyNamedScreenshots.isEmpty, isTrue);
  });

  test('beginSession clears and sets retention', () {
    FannyNamedScreenshots.put(
      FannyNamedScreenshot(name: 'old', bytes: Uint8List.fromList([1])),
    );
    FannyNamedScreenshots.beginSession(retainAcrossFlows: true);
    expect(FannyNamedScreenshots.isEmpty, isTrue);
    expect(FannyNamedScreenshots.retainAcrossFlows, isTrue);
  });
}
