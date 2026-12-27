// Thin shim kept so older scripts keep working. Prefer:
//
//   dart run fanny:fanny_ci --vm-service-uri <uri> [options]
//
// This forwards a positional URI and the old `--flag=value` options to
// `bin/fanny_ci.dart`.
import 'dart:io';

import '../bin/fanny_ci.dart' as ci;

Future<void> main(List<String> args) async {
  exitCode = await ci.runFannyCi(_forward(args));
}

List<String> _forward(List<String> args) {
  final out = <String>[];
  final positional = <String>[];
  for (final arg in args) {
    if (arg.startsWith('--')) {
      out.add(arg);
    } else {
      positional.add(arg);
    }
  }
  if (positional.isNotEmpty &&
      !args.any(
        (a) =>
            a == '--vm-service-uri' ||
            a.startsWith('--vm-service-uri=') ||
            a == '--vm-service-uri-file' ||
            a.startsWith('--vm-service-uri-file='),
      )) {
    out.insert(0, '--vm-service-uri=${positional.first}');
    positional.removeAt(0);
  }
  out.addAll(positional);
  return out;
}
