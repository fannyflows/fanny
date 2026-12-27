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
