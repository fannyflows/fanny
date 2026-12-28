import 'dart:io';

import 'package:fanny_mcp/fanny_mcp.dart';

/// Connects to a running Flutter app and pings Fanny over the VM Service.
///
/// Start the app with a URI file, then run this example:
///
/// ```sh
/// flutter run --vmservice-out-file=.fanny-vm-uri
/// dart run example/example.dart .fanny-vm-uri
/// ```
Future<void> main(List<String> args) async {
  final uriFile = args.isEmpty ? '.fanny-vm-uri' : args.first;
  final client = FannyVmClient(uriSource: FileVmServiceUri(uriFile));

  try {
    final ping = await client.call('ping');
    stdout.writeln(
      'Connected. Fanny protocol ${ping['protocol']}, '
      'methods: ${ping['methods']}',
    );
  } on VmServiceException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } finally {
    await client.close();
  }
}
