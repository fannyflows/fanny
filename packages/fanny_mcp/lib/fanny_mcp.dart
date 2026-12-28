/// Helpers for talking to a live Fanny-enabled Flutter app.
///
/// Use [FannyVmClient] to call Fanny's `ext.fanny.*` VM Service extensions
/// over a loopback URI, or run the `fanny_mcp` executable for the MCP stdio
/// server that wraps the same bridge.
library;

export 'src/compact_outline.dart'
    show compactOutline, isTruncatedOutline, outlineElements;
export 'src/outline_diff.dart'
    show OutlineDiff, OutlineDiffEntry, diffOutlines, outlineDiffFormat;
export 'src/untrusted_app_data.dart'
    show
        frameUntrustedAppData,
        unwrapUntrustedAppData,
        untrustedAppDataClose,
        untrustedAppDataOpen;
export 'src/vm_service_client.dart'
    show
        FannyVmClient,
        FileVmServiceUri,
        FixedVmServiceUri,
        VmServiceException,
        VmServiceUriSource,
        validateLoopbackUri;
