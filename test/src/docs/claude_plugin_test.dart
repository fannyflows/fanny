@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Plugin and marketplace names Claude Code will install.
final _name = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

const _pluginDir = 'claude-code-plugin';
const _pluginManifest = '$_pluginDir/.claude-plugin/plugin.json';

Map<String, dynamic> _json(String path) {
  final file = File(path);
  expect(file.existsSync(), isTrue, reason: '$path is missing');
  final decoded = jsonDecode(file.readAsStringSync());
  expect(decoded, isA<Map>(), reason: '$path must be a JSON object');
  return (decoded as Map).cast<String, dynamic>();
}

String _pubspecVersion() {
  final match = RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(File('pubspec.yaml').readAsStringSync());
  expect(match, isNotNull, reason: 'pubspec.yaml declares no version');
  return match!.group(1)!;
}

/// The plugin directory a marketplace [source] names, resolved from the
/// repository root the way Claude Code resolves it.
Directory _pluginRoot(Object? source) {
  expect(source, isA<String>(), reason: 'plugin source must be a path');
  final path = source! as String;
  expect(
    path.startsWith('./'),
    isTrue,
    reason: 'relative source "$path" must start with "./"',
  );
  expect(path.contains('..'), isFalse, reason: 'source must not contain ..');
  final dir = Directory(path.substring(2));
  expect(
    dir.existsSync(),
    isTrue,
    reason: 'plugin source $path does not exist',
  );
  return dir;
}

List<Directory> _skillDirs(Directory root) {
  expect(root.existsSync(), isTrue, reason: '${root.path} is missing');
  final found = <Directory>[
    for (final entry in root.listSync())
      if (entry is Directory && File('${entry.path}/SKILL.md').existsSync())
        entry,
  ]..sort((a, b) => a.path.compareTo(b.path));
  expect(found, isNotEmpty, reason: '${root.path} ships no skills');
  return found;
}

String _folderName(Directory dir) {
  final parts = dir.uri.pathSegments.where((part) => part.isNotEmpty);
  return parts.last;
}

Map<String, String> _frontmatter(File skill) {
  final lines = skill.readAsLinesSync();
  expect(lines, isNotEmpty);
  expect(lines.first.trim(), '---', reason: '${skill.path} has no frontmatter');
  final out = <String, String>{};
  for (final line in lines.skip(1)) {
    if (line.trim() == '---') break;
    final colon = line.indexOf(':');
    if (colon > 0) {
      out[line.substring(0, colon).trim()] = line.substring(colon + 1).trim();
    }
  }
  return out;
}

/// Files under [root], keyed by path relative to [root].
Map<String, List<int>> _tree(Directory root) {
  final out = <String, List<int>>{};
  for (final entity in root.listSync(recursive: true)) {
    if (entity is! File) continue;
    final path = entity.path.replaceAll(r'\', '/');
    final prefix = '${root.path.replaceAll(r'\', '/')}/';
    out[path.substring(prefix.length)] = entity.readAsBytesSync();
  }
  return out;
}

/// Markdown targets in [markdown], ignoring fenced code.
Iterable<String> _targets(String markdown) sync* {
  final prose = markdown.replaceAll(RegExp(r'```[\s\S]*?```'), '');
  for (final match in RegExp(r'\]\(([^)\s]+)\)').allMatches(prose)) {
    yield match.group(1)!;
  }
}

String _resolve(File from, String target) {
  final path = from.path.replaceAll(r'\', '/');
  final base = path.contains('/')
      ? path.substring(0, path.lastIndexOf('/'))
      : '.';
  final segments = <String>[];
  for (final segment in '$base/$target'.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.isNotEmpty) segments.removeLast();
      continue;
    }
    segments.add(segment);
  }
  return segments.join('/');
}

void _expectMetadata(Map<dynamic, dynamic> fields, String where) {
  expect(fields['homepage'], 'https://fannyflows.dev', reason: where);
  expect(
    fields['repository'],
    'https://github.com/fannyflows/fanny',
    reason: where,
  );
  expect(fields['license'], 'Apache-2.0', reason: where);
  final author = fields['author'];
  expect(author, isA<Map>(), reason: '$where has no author');
  expect((author as Map)['name'], 'Juan SOLO', reason: where);
}

void _expectSkillLinks(Directory skill) {
  for (final doc
      in skill
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.md'))) {
    for (final target in _targets(doc.readAsStringSync())) {
      if (target.startsWith('http') ||
          target.startsWith('mailto:') ||
          target.startsWith('#')) {
        continue;
      }
      final fileTarget = target.split('#').first;
      if (fileTarget.isEmpty) continue;
      final resolved = _resolve(doc, fileTarget);
      expect(
        File(resolved).existsSync() || Directory(resolved).existsSync(),
        isTrue,
        reason: '${doc.path} links to missing $target',
      );
    }
  }
}

void main() {
  late Map<String, dynamic> marketplace;
  late Map<String, dynamic> entry;
  late Map<String, dynamic> plugin;
  late Directory pluginRoot;

  setUpAll(() {
    expect(
      File('pubspec.yaml').existsSync(),
      isTrue,
      reason: 'run from the package root',
    );
    marketplace = _json('.claude-plugin/marketplace.json');
    plugin = _json(_pluginManifest);
    final plugins = marketplace['plugins'];
    expect(plugins, isA<List>(), reason: 'marketplace plugins must be a list');
    expect(plugins, hasLength(1));
    entry = ((plugins as List).single as Map).cast<String, dynamic>();
    pluginRoot = _pluginRoot(entry['source']);
  });

  test('the marketplace has the fields Claude Code requires', () {
    expect(marketplace['name'], 'fanny');
    expect(_name.hasMatch(marketplace['name'] as String), isTrue);
    final owner = marketplace['owner'];
    expect(owner, isA<Map>(), reason: 'marketplace owner is required');
    expect((owner as Map)['name'], 'Juan SOLO');
    expect(entry['name'], 'fanny');
    expect(_name.hasMatch(entry['name'] as String), isTrue);
    expect(entry['source'], './$_pluginDir');
    expect(pluginRoot.path, _pluginDir);
  });

  test('plugin.json matches the marketplace entry and the package', () {
    expect(
      File('${pluginRoot.path}/.claude-plugin/plugin.json').existsSync(),
      isTrue,
      reason: 'the plugin root must hold .claude-plugin/plugin.json',
    );
    expect(
      File('.claude-plugin/plugin.json').existsSync(),
      isFalse,
      reason: 'the marketplace root is not the plugin root',
    );
    expect(
      Directory('${pluginRoot.path}/bin').existsSync(),
      isFalse,
      reason: 'a plugin bin/ directory would put package scripts on PATH',
    );
    expect(plugin['name'], entry['name']);
    expect(plugin['name'], 'fanny');
    expect(plugin['version'], _pubspecVersion());
    expect(entry['version'], plugin['version']);
    _expectMetadata(plugin, 'plugin.json');
    _expectMetadata(entry, 'marketplace entry');
    expect(
      File('LICENSE').readAsStringSync(),
      contains('Apache License'),
      reason: 'plugin license must match the repository LICENSE',
    );
  });

  test('the plugin skills are the skills the package ships', () {
    final packaged = _tree(Directory('skills'));
    final shipped = _tree(Directory('$_pluginDir/skills'));
    expect(
      shipped.keys.toList()..sort(),
      packaged.keys.toList()..sort(),
      reason: '$_pluginDir/skills must list the same files as skills/',
    );
    for (final path in packaged.keys) {
      expect(
        shipped[path],
        packaged[path],
        reason: '$_pluginDir/skills/$path differs from skills/$path',
      );
    }
  });

  test('every skill the plugin loads exists and declares its folder name', () {
    final skills = _skillDirs(Directory('${pluginRoot.path}/skills'));
    expect(
      skills.map(_folderName),
      containsAll([
        'fanny-flow',
        'fanny-setup',
        'fanny-host-hooks',
        'fanny-migrate',
      ]),
    );

    final manifestSkills = plugin['skills'];
    if (manifestSkills != null) {
      final paths = manifestSkills is List ? manifestSkills : [manifestSkills];
      for (final path in paths) {
        expect(path, isA<String>());
        final value = path as String;
        expect(
          value == '.' || value.startsWith('./'),
          isTrue,
          reason: 'skills path $value must be "." or start with "./"',
        );
        final resolved = value == '.' || value == './'
            ? pluginRoot.path
            : '${pluginRoot.path}/${value.substring(2)}';
        expect(
          Directory(resolved).existsSync(),
          isTrue,
          reason: 'plugin.json skills path $value is missing',
        );
      }
    }

    for (final skill in skills) {
      final name = _folderName(skill);
      final file = File('${skill.path}/SKILL.md');
      final front = _frontmatter(file);
      expect(front['name'], name, reason: '${file.path} name');
      expect(front['description'] ?? '', isNotEmpty, reason: file.path);
      _expectSkillLinks(skill);
    }

    expect(
      File(
        '$_pluginDir/skills/fanny-flow/reference/flow-rules.md',
      ).existsSync(),
      isTrue,
      reason: 'fanny-flow reads reference/flow-rules.md',
    );
  });

  test('plugin files stay on the public host and the install doc links', () {
    final scanned = <String>[
      '.claude-plugin/marketplace.json',
      _pluginManifest,
      'doc/claude-code-plugin.md',
      for (final skill in _skillDirs(Directory('$_pluginDir/skills')))
        for (final file
            in skill
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.md')))
          file.path,
    ];
    // Keep the legacy host split so this source file itself stays clean.
    final legacyHost = ['love', 'mydocs', '.com'].join();
    for (final path in scanned) {
      expect(
        File(path).readAsStringSync(),
        isNot(contains(legacyHost)),
        reason: path,
      );
    }

    final doc = File('doc/claude-code-plugin.md');
    expect(doc.existsSync(), isTrue);
    final body = doc.readAsStringSync();
    expect(body, contains('/plugin marketplace add fannyflows/fanny'));
    expect(body, contains('/plugin install fanny@fanny'));
    for (final target in _targets(body)) {
      if (target.startsWith('http') || target.startsWith('#')) continue;
      final file = target.split('#').first;
      if (file.isEmpty) continue;
      final resolved = _resolve(doc, file);
      expect(
        File(resolved).existsSync() || Directory(resolved).existsSync(),
        isTrue,
        reason: 'doc/claude-code-plugin.md links to missing $target',
      );
    }
  });
}
