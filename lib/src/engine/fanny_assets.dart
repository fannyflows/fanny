import 'package:fanny/src/engine/fanny_flow_folders.dart';

/// Asset path prefixes scanned for `*.json` flow catalogs.
///
/// The default is [kDefaultFlowPrefix] (`assets/dev_flows/`). A host app can:
///
/// - **Replace** the list with [setPrefixes] (or `UiFlowConfig.configure`
///   `flowFolders:`) — including package assets such as
///   `packages/oz_checkout/flows/`.
/// - **Append** with `prefixes.add('assets/qa_flows/')` the way older apps do.
///
/// [prefixes] is the single runtime source of truth the catalog loader reads.
/// CLI tools (`fanny_lint`, …) resolve folders separately via
/// [resolveFlowFolders] (explicit args → pubspec `fanny.flows` → default) and
/// do not mutate [prefixes].
///
/// [extraCatalog] is an optional catalog the host loads itself (network,
/// file, or memory). Fanny does not fetch URLs, and tags what comes back with
/// [extraCatalogLabel]. Return the same JSON as an
/// asset file (`{"flows":[...]}`); a fenced code block is accepted. Null or
/// empty skips. A throw keeps the asset flows and shows the error. Called
/// once when the runner page opens. On the same `id`, the host catalog
/// replaces the asset copy.
abstract final class FannyAssets {
  /// Default asset prefix when nothing else is configured.
  static const defaultPrefix = kDefaultFlowPrefix;

  /// Folders the catalog loader scans (trailing `/`). Mutable; prefer
  /// [setPrefixes] when replacing the whole list.
  static final prefixes = <String>[defaultPrefix];

  /// Replaces [prefixes] with [folders] (normalised to trailing `/`).
  ///
  /// Empty [folders] restores [defaultPrefix]. Subfolders are included by
  /// prefix match on the asset manifest — list the parent folder once.
  static void setPrefixes(Iterable<String> folders) {
    final next = normalizeFlowPrefixes(folders);
    prefixes
      ..clear()
      ..addAll(next);
  }

  /// Restores [prefixes] to `[defaultPrefix]`.
  static void resetPrefixes() => setPrefixes([defaultPrefix]);

  /// Empty-state copy for the flow list: which folders were searched and how
  /// to change them.
  static String get emptyCatalogMessage {
    final folders = [
      for (final prefix in prefixes) asFlowFolder(prefix),
    ];
    final listed = folders.length == 1
        ? folders.single
        : folders.map((f) => '• $f').join('\n');
    final where = folders.length == 1
        ? 'Add .json files to $listed.'
        : 'Add .json files under:\n$listed';
    return 'No flows found.\n'
        '$where\n'
        'Change folders with FannyAssets.setPrefixes / '
        'UiFlowConfig.configure(flowFolders: …), '
        'or fanny: flows: in pubspec.yaml.';
  }

  /// Host-supplied catalog JSON, merged after assets when the runner opens.
  static Future<String?> Function()? extraCatalog;

  /// The tag the flow list puts on flows that came from [extraCatalog].
  ///
  /// Fanny cannot tell where that JSON came from — it asks for a string and
  /// the host decides whether to read a file, hold it in memory or fetch it —
  /// so the host names it. Set it to `Remote` when the catalog comes down
  /// over HTTP and the list says so on every flow it brought.
  static String extraCatalogLabel = 'Host';
}
