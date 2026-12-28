// The version of the flow JSON format a catalog declares.
//
// Flutter-free on purpose: `FlowCatalogLint` reads it under the plain Dart VM.
library;

/// The `fannyFlow` format version at the top of a catalog.
///
/// A catalog without the field is read as `1.0`. A major version this
/// package does not support is rejected; a newer minor version loads with a
/// warning.
final class FannyFlowFormat {
  const FannyFlowFormat._(this.major, this.minor, {this.error, this.warning});

  /// Top-level catalog key that holds the version.
  static const field = 'fannyFlow';

  /// The version this package writes and fully understands.
  static const current = '1.0';

  static const _major = 1;
  static const _minor = 0;

  /// Where the published JSON Schema for [current] lives.
  static const schemaUrl = 'https://lovemydocs.github.io/fanny/schema/1.0.json';

  static final _pattern = RegExp(r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$');

  /// Reads the version of a decoded [catalog].
  static FannyFlowFormat of(Map<dynamic, dynamic> catalog) {
    if (!catalog.containsKey(field)) return const FannyFlowFormat._(1, 0);
    final raw = catalog[field];
    final match = raw is String ? _pattern.firstMatch(raw) : null;
    final major = match == null ? null : int.tryParse(match.group(1)!);
    final minor = match == null ? null : int.tryParse(match.group(2)!);
    if (major == null || minor == null) {
      return FannyFlowFormat._(
        0,
        0,
        error:
            '"$field" must be a "major.minor" string such as "$current", '
            'got ${raw is String ? '"$raw"' : '$raw'}.',
      );
    }
    if (major != _major) {
      return FannyFlowFormat._(
        major,
        minor,
        error:
            'Unsupported flow format $major.$minor: this Fanny reads '
            '$_major.x ($current).',
      );
    }
    if (minor > _minor) {
      return FannyFlowFormat._(
        major,
        minor,
        warning:
            'Flow format $major.$minor is newer than $current; keys added '
            'since then are ignored.',
      );
    }
    return FannyFlowFormat._(major, minor);
  }

  final int major;
  final int minor;

  /// Why the catalog cannot be read, or null when it can.
  final String? error;

  /// Set when the catalog declares a newer minor version.
  final String? warning;

  bool get isSupported => error == null;

  @override
  String toString() => '$major.$minor';
}
