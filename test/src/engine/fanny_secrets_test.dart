import 'dart:convert';

import 'package:fanny/src/engine/fanny_secrets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(FannySecrets.clear);
  tearDown(FannySecrets.clear);

  test('mask replaces a registered secret and leaves other text', () {
    FannySecrets.register('field-note');
    expect(
      FannySecrets.mask('password=field-note ok'),
      'password=${FannySecrets.redacted} ok',
    );
    expect(FannySecrets.mask('nothing here'), 'nothing here');
  });

  test('mask replaces URL-encoded and base64 forms', () {
    const secret = 'p@ss word/1';
    FannySecrets.register(secret);
    final encoded = Uri.encodeComponent(secret);
    final b64 = base64Encode(utf8.encode(secret));
    final b64Url = base64Url.encode(utf8.encode(secret));

    expect(FannySecrets.mask('q=$encoded'), 'q=${FannySecrets.redacted}');
    expect(FannySecrets.mask('Auth: $b64'), 'Auth: ${FannySecrets.redacted}');
    expect(
      FannySecrets.mask('token=$b64Url'),
      'token=${FannySecrets.redacted}',
    );
  });

  test('considerVar registers password-like names only', () {
    FannySecrets.considerVar('password', 'secret-a');
    FannySecrets.considerVar('accessToken', 'secret-b');
    FannySecrets.considerVar('title', 'not-a-secret');
    FannySecrets.considerVar('count', 3);

    expect(FannySecrets.mask('secret-a'), FannySecrets.redacted);
    expect(FannySecrets.mask('secret-b'), FannySecrets.redacted);
    expect(FannySecrets.mask('not-a-secret'), 'not-a-secret');
  });

  test('maskDeep walks maps and lists', () {
    FannySecrets.register('tokensecret');
    final masked = FannySecrets.maskDeep({
      'curl': 'Bearer tokensecret',
      'items': ['tokensecret', 1],
    });
    expect(masked, {
      'curl': 'Bearer ${FannySecrets.redacted}',
      'items': [FannySecrets.redacted, 1],
    });
  });

  test('empty and blank values are ignored', () {
    FannySecrets.register('');
    FannySecrets.register('   ');
    expect(FannySecrets.isEmpty, isTrue);
    expect(FannySecrets.mask('x'), 'x');
  });

  test('values shorter than minLength are ignored', () {
    FannySecrets.register('abc');
    expect(FannySecrets.isEmpty, isTrue);
    FannySecrets.register('abcd');
    expect(FannySecrets.mask('abcd'), FannySecrets.redacted);
  });
}
