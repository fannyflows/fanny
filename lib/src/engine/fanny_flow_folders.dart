/// Default and pubspec-resolved flow catalog folders.
///
/// Flutter-free so `fanny_lint` / `fanny_context` can share it under the plain
/// Dart VM. Runtime scanning still goes through [FannyAssets.prefixes] — call
/// `FannyAssets.setPrefixes` after resolving folders for the live app.
library;

/// On-disk / CLI form of the default catalog folder (no trailing slash).
const kDefaultFlowFolder = 'assets/dev_flows';

/// Asset-manifest form of the default catalog folder (trailing slash).
const kDefaultFlowPrefix = 'assets/dev_flows/';

/// Ensures a folder path ends with `/` for [AssetManifest] prefix matching.
String asFlowPrefix(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return kDefaultFlowPrefix;
  return trimmed.endsWith('/') ? trimmed : '$trimmed/';
}

/// Drops a trailing `/` for directory arguments (`fanny_lint`, shell paths).
String asFlowFolder(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return kDefaultFlowFolder;
  if (trimmed.length > 1 && trimmed.endsWith('/')) {
    return trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

/// Normalises a list of folder paths to asset prefixes (trailing `/`).
///
/// Empty input becomes `[kDefaultFlowPrefix]`. Duplicates (after trim) are
/// dropped while preserving order.
List<String> normalizeFlowPrefixes(Iterable<String> folders) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in folders) {
    final prefix = asFlowPrefix(raw);
    if (seen.add(prefix)) out.add(prefix);
  }
  if (out.isEmpty) return [kDefaultFlowPrefix];
  return out;
}

/// Same as [normalizeFlowPrefixes] but without trailing slashes.
List<String> normalizeFlowFolders(Iterable<String> folders) {
  return [
    for (final prefix in normalizeFlowPrefixes(folders)) asFlowFolder(prefix),
  ];
}

/// Reads `fanny: flows:` from a pubspec. Returns null when the section is
/// absent; an empty list when it is present but has no usable entries.
///
/// Line-based, not a full YAML parse — keeps the package dependency-free.
/// Accepts:
/// ```yaml
/// fanny:
///   flows:
///     - assets/qa_flows/
///     - packages/oz_checkout/flows/
/// ```
List<String>? parseFannyFlowsFromPubspec(String contents) {
  final lines = contents.split('\n');
  var inFanny = false;
  var inFlows = false;
  var fannyIndent = -1;
  var flowsIndent = -1;
  final found = <String>[];
  var sawFlowsKey = false;

  for (final raw in lines) {
    final hash = raw.indexOf('#');
    final line = hash < 0 ? raw : raw.substring(0, hash);
    if (line.trim().isEmpty) continue;

    final indent = _leadingSpaces(line);
    final trimmed = line.trim();

    if (!inFanny) {
      if (trimmed == 'fanny:' || trimmed.startsWith('fanny:')) {
        inFanny = true;
        fannyIndent = indent;
      }
      continue;
    }

    if (indent <= fannyIndent && trimmed.isNotEmpty) {
      break;
    }

    if (!inFlows) {
      if (trimmed == 'flows:' || trimmed.startsWith('flows:')) {
        sawFlowsKey = true;
        inFlows = true;
        flowsIndent = indent;
      }
      continue;
    }

    if (indent <= flowsIndent && trimmed.isNotEmpty) {
      inFlows = false;
      if (indent <= fannyIndent) break;
      continue;
    }

    if (!trimmed.startsWith('-')) continue;
    final entry = trimmed
        .substring(1)
        .trim()
        .replaceAll(RegExp(r'''^["']|["']$'''), '');
    if (entry.isNotEmpty) found.add(entry);
  }

  if (!sawFlowsKey) return null;
  return found;
}

/// Resolves catalog folders for CLI / CI.
///
/// Precedence: [explicit] (CLI args / action inputs) → pubspec `fanny.flows`
/// → [kDefaultFlowFolder]. Always returns at least one folder.
List<String> resolveFlowFolders({
  List<String>? explicit,
  String? pubspecYaml,
}) {
  if (explicit != null && explicit.isNotEmpty) {
    return normalizeFlowFolders(explicit);
  }
  if (pubspecYaml != null) {
    final fromPubspec = parseFannyFlowsFromPubspec(pubspecYaml);
    if (fromPubspec != null && fromPubspec.isNotEmpty) {
      return normalizeFlowFolders(fromPubspec);
    }
  }
  return [kDefaultFlowFolder];
}

int _leadingSpaces(String line) {
  var n = 0;
  while (n < line.length && line.codeUnitAt(n) == 0x20) {
    n++;
  }
  return n;
}
