// Pins example/assets/dev_flows to a tagged fannyflows/demo-flows release.
//
//   dart run tool/sync_demo_flows.dart
//   dart run tool/sync_demo_flows.dart --check
//
// Reads example/demo_flows.lock, downloads that tag's archive, verifies the
// archive checksum and each field-desk/index.json sha256, then writes the
// listed flow files into example/assets/dev_flows (or fails --check when they
// drift). Local files that are not in the pin are left alone and reported.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _lockPath = 'example/demo_flows.lock';
const _destDir = 'example/assets/dev_flows';
const _indexName = 'index.json';

Never _fail(String message, {int code = 1}) {
  stderr.writeln(message);
  exit(code);
}

Map<String, dynamic> _readLock(File file) {
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    _fail('$_lockPath must be a JSON object.');
  }
  for (final key in [
    'version',
    'archive_url',
    'archive_sha256',
    'source_dir',
  ]) {
    final value = decoded[key];
    if (value is! String || value.isEmpty) {
      _fail('$_lockPath is missing a non-empty "$key".');
    }
  }
  return decoded;
}

Future<List<int>> _download(Uri url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _fail('Download failed (${response.statusCode}) for $url');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  } finally {
    client.close(force: true);
  }
}

/// SHA-256 hex digest via `sha256sum` (Linux CI) or `shasum -a 256` (macOS).
String _sha256Bytes(List<int> bytes, Directory work) {
  final file = File('${work.path}/hash-input.bin')
    ..writeAsBytesSync(bytes, flush: true);
  return _sha256File(file);
}

String _sha256File(File file) {
  ProcessResult result = Process.runSync('sha256sum', [file.path]);
  if (result.exitCode != 0) {
    result = Process.runSync('shasum', ['-a', '256', file.path]);
  }
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    _fail('Could not compute sha256 (need sha256sum or shasum).');
  }
  final line = (result.stdout as String).trim();
  final digest = line.split(RegExp(r'\s+')).first.toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
    _fail('Unexpected sha256 output: $line');
  }
  return digest;
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Directory _extractArchive(List<int> bytes, Directory work) {
  final archiveFile = File('${work.path}/demo-flows.tar.gz');
  archiveFile.writeAsBytesSync(bytes, flush: true);
  final out = Directory('${work.path}/extract')..createSync();
  final result = Process.runSync('tar', [
    '-xzf',
    archiveFile.path,
    '-C',
    out.path,
  ]);
  if (result.exitCode != 0) {
    stderr.write(result.stderr);
    _fail('tar failed while extracting the demo-flows archive.');
  }
  return out;
}

Directory _findSourceDir(Directory extractRoot, String sourceDir) {
  for (final entity in extractRoot.listSync(recursive: true)) {
    if (entity is! Directory) continue;
    final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
    if (segments.isEmpty || segments.last != sourceDir) continue;
    if (File('${entity.path}/$_indexName').existsSync()) {
      return entity;
    }
  }
  _fail('Could not find $sourceDir/$_indexName inside the archive.');
}

class _PinnedFlow {
  _PinnedFlow({required this.file, required this.id, required this.sha256});

  final String file;
  final String id;
  final String sha256;
}

List<_PinnedFlow> _readIndex(File indexFile) {
  final decoded = jsonDecode(indexFile.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    _fail('$_indexName must be a JSON object.');
  }
  final flows = decoded['flows'];
  if (flows is! List || flows.isEmpty) {
    _fail('$_indexName has no flows list.');
  }
  final pinned = <_PinnedFlow>[];
  for (final entry in flows) {
    if (entry is! Map) {
      _fail('$_indexName has a non-object flow entry.');
    }
    final file = entry['file'];
    final id = entry['id'];
    final digest = entry['sha256'];
    if (file is! String ||
        file.isEmpty ||
        id is! String ||
        id.isEmpty ||
        digest is! String ||
        digest.isEmpty) {
      _fail('$_indexName entry is missing file/id/sha256.');
    }
    if (file.contains('/') || file.contains('\\') || file == _indexName) {
      _fail('Refusing unexpected flow path in index: $file');
    }
    pinned.add(_PinnedFlow(file: file, id: id, sha256: digest.toLowerCase()));
  }
  return pinned;
}

void _verifySourceFlows(Directory source, List<_PinnedFlow> pinned) {
  for (final flow in pinned) {
    final file = File('${source.path}/${flow.file}');
    if (!file.existsSync()) {
      _fail('Archive is missing ${flow.file} (id ${flow.id}).');
    }
    final actual = _sha256File(file);
    if (actual != flow.sha256) {
      _fail(
        'Archive sha256 mismatch for ${flow.file}: '
        'index has ${flow.sha256}, file has $actual.',
      );
    }
  }
}

List<String> _localExtras(Directory dest, Set<String> pinnedNames) {
  if (!dest.existsSync()) return const [];
  final extras = <String>[];
  for (final entity in dest.listSync()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    if (!name.endsWith('.json')) continue;
    if (!pinnedNames.contains(name)) extras.add(name);
  }
  extras.sort();
  return extras;
}

int _comparePinned(Directory dest, Directory source, List<_PinnedFlow> pinned) {
  var mismatches = 0;
  for (final flow in pinned) {
    final local = File('${dest.path}/${flow.file}');
    final remote = File('${source.path}/${flow.file}');
    if (!local.existsSync()) {
      stderr.writeln('Missing pinned flow: $_destDir/${flow.file}');
      mismatches++;
      continue;
    }
    final localBytes = local.readAsBytesSync();
    final remoteBytes = remote.readAsBytesSync();
    final localDigest = _sha256File(local);
    if (localDigest != flow.sha256 || !_bytesEqual(localBytes, remoteBytes)) {
      stderr.writeln(
        'Drift in $_destDir/${flow.file}: '
        'local $localDigest, pinned ${flow.sha256}.',
      );
      mismatches++;
    }
  }
  return mismatches;
}

void _writePinned(Directory dest, Directory source, List<_PinnedFlow> pinned) {
  dest.createSync(recursive: true);
  var wrote = 0;
  for (final flow in pinned) {
    final from = File('${source.path}/${flow.file}');
    final to = File('${dest.path}/${flow.file}');
    final bytes = from.readAsBytesSync();
    if (to.existsSync() && _bytesEqual(to.readAsBytesSync(), bytes)) {
      continue;
    }
    to.writeAsBytesSync(bytes, flush: true);
    wrote++;
  }
  if (wrote == 0) {
    stdout.writeln('$_destDir already matches the pinned demo-flows release.');
  } else {
    stdout.writeln('Wrote $wrote flow file(s) into $_destDir.');
  }
}

void _reportExtras(List<String> extras) {
  if (extras.isEmpty) return;
  stdout.writeln('Local-only files in $_destDir (not in the pin; left alone):');
  for (final name in extras) {
    stdout.writeln('  - $name');
  }
}

Future<void> main(List<String> args) async {
  final checkOnly = args.contains('--check');
  for (final arg in args) {
    if (arg == '--check') continue;
    _fail(
      'Unknown argument: $arg\n'
      'Usage: dart run tool/sync_demo_flows.dart [--check]',
    );
  }

  final lockFile = File(_lockPath);
  if (!lockFile.existsSync()) {
    _fail('No $_lockPath. Run this from the repository root.', code: 2);
  }
  final lock = _readLock(lockFile);
  final version = lock['version'] as String;
  final archiveUrl = Uri.parse(lock['archive_url'] as String);
  final expectedArchiveSha = (lock['archive_sha256'] as String).toLowerCase();
  final sourceDirName = lock['source_dir'] as String;

  stdout.writeln('Pin: demo-flows $version');
  stdout.writeln('Downloading $archiveUrl …');
  final archiveBytes = await _download(archiveUrl);

  final work = Directory.systemTemp.createTempSync('sync_demo_flows_');
  try {
    final actualArchiveSha = _sha256Bytes(archiveBytes, work);
    if (actualArchiveSha != expectedArchiveSha) {
      _fail(
        'Archive sha256 mismatch for $version.\n'
        '  lock:     $expectedArchiveSha\n'
        '  download: $actualArchiveSha\n'
        'Update example/demo_flows.lock after verifying the release archive.',
      );
    }
    stdout.writeln('Archive sha256 ok.');

    final extractRoot = _extractArchive(archiveBytes, work);
    final source = _findSourceDir(extractRoot, sourceDirName);
    final indexFile = File('${source.path}/$_indexName');
    final pinned = _readIndex(indexFile);
    _verifySourceFlows(source, pinned);
    stdout.writeln(
      'Index sha256s ok (${pinned.length} flows under $sourceDirName/).',
    );

    final dest = Directory(_destDir);
    final pinnedNames = {for (final f in pinned) f.file};
    final extras = _localExtras(dest, pinnedNames);

    if (checkOnly) {
      final mismatches = _comparePinned(dest, source, pinned);
      _reportExtras(extras);
      if (mismatches > 0) {
        _fail(
          '\n$_destDir does not match demo-flows $version.\n'
          'Edit flows in https://github.com/fannyflows/demo-flows, '
          'cut a release, bump example/demo_flows.lock, then run:\n'
          '  dart run tool/sync_demo_flows.dart\n'
          'Do not edit the pinned files under $_destDir directly.',
        );
      }
      stdout.writeln('$_destDir matches demo-flows $version.');
      return;
    }

    _writePinned(dest, source, pinned);
    _reportExtras(extras);
  } finally {
    try {
      work.deleteSync(recursive: true);
    } catch (_) {}
  }
}
