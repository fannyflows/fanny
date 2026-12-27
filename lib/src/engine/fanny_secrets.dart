// Redacts registered secret values in report and export text.
//
// Flutter-free on purpose: reports and the gate CLI import this, and the
// same masking must work under the plain Dart VM.
library;

import 'dart:convert';

/// Replaces registered secret values with `***` in reports and exports.
///
/// Hosts call [register] (or [registerAll]) with values that must not leave
/// the device. [considerVar] also picks up values whose names look like
/// secrets (`password`, `token`, `secret`, …) when a step extracts them.
///
/// Every form of a registered value is replaced: the literal text, its
/// URL-encoded form, and its base64 (standard and URL-safe, with or without
/// padding). Empty strings are ignored.
abstract final class FannySecrets {
  static final Set<String> _secrets = {};

  /// Placeholder written in place of a secret.
  static const redacted = '***';

  /// Var name fragments that [considerVar] treats as secrets.
  static const secretNameHints = <String>{
    'password',
    'passwd',
    'secret',
    'token',
    'apikey',
    'api_key',
    'accesskey',
    'access_key',
    'privatekey',
    'private_key',
    'auth',
    'credential',
  };

  /// Shortest value [register] accepts. Shorter strings are ignored so a
  /// two-character password cannot punch holes through a base64 PNG.
  static const minLength = 4;

  /// Registers [value] so later [mask] / [maskDeep] calls redact it.
  static void register(String value) {
    final trimmed = value.trim();
    if (trimmed.length < minLength) return;
    _secrets.add(trimmed);
  }

  /// Registers every non-empty string in [values].
  static void registerAll(Iterable<String> values) {
    for (final value in values) {
      register(value);
    }
  }

  /// Registers [value] when [name] looks like a secret (password, token, …).
  static void considerVar(String name, Object? value) {
    if (value is! String) return;
    if (!_looksSecret(name)) return;
    register(value);
  }

  /// Whether any secrets are registered.
  static bool get isEmpty => _secrets.isEmpty;

  /// Clears every registered secret. Tests call this between cases.
  static void clear() => _secrets.clear();

  /// Replaces every registered secret (and encoded forms) in [text].
  static String mask(String text) {
    if (text.isEmpty || _secrets.isEmpty) return text;
    var out = text;
    // Longest first so a longer secret is not left as fragments of a shorter
    // one that is also registered.
    final ordered = _secrets.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final secret in ordered) {
      out = out.replaceAll(secret, redacted);
      final encoded = Uri.encodeComponent(secret);
      if (encoded != secret) {
        out = out.replaceAll(encoded, redacted);
      }
      final bytes = utf8.encode(secret);
      for (final form in _base64Forms(bytes)) {
        if (form.isNotEmpty) out = out.replaceAll(form, redacted);
      }
    }
    return out;
  }

  /// Walks Maps and Lists, masking every String. Other values are left as is.
  static dynamic maskDeep(dynamic value) {
    if (value is String) return mask(value);
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key: maskDeep(entry.value),
      };
    }
    if (value is List) {
      return [for (final child in value) maskDeep(child)];
    }
    return value;
  }

  static bool _looksSecret(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.isEmpty) return false;
    final compact = lower.replaceAll(RegExp(r'[^a-z0-9_]'), '');
    for (final hint in secretNameHints) {
      if (compact == hint || compact.contains(hint)) return true;
    }
    return false;
  }

  static Iterable<String> _base64Forms(List<int> bytes) sync* {
    final standard = base64Encode(bytes);
    yield standard;
    yield _stripPadding(standard);
    final url = base64Url.encode(bytes);
    yield url;
    yield _stripPadding(url);
  }

  static String _stripPadding(String value) {
    var end = value.length;
    while (end > 0 && value.codeUnitAt(end - 1) == 0x3d /* = */) {
      end--;
    }
    return end == value.length ? value : value.substring(0, end);
  }
}
