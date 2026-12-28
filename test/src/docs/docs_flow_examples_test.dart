@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Validates published flow catalogs embedded in docs / the landing page
/// against Flow Format 1.0 (`spec/schema/1.0.json`).
///
/// Keeps README, quickstart, and the site hero example from drifting away
/// from required step fields such as `name`.

Map<String, dynamic> _schema() =>
    jsonDecode(File('spec/schema/1.0.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _defs(Map<String, dynamic> schema) =>
    (schema[r'$defs'] as Map).cast<String, dynamic>();

void _check(
  Map<String, dynamic> schema,
  String defName,
  Object? value,
  String path,
  List<String> errors,
) {
  final def = (_defs(schema)[defName] as Map).cast<String, dynamic>();
  _checkObject(schema, def, value, path, errors);
}

void _checkObject(
  Map<String, dynamic> schema,
  Map<String, dynamic> def,
  Object? value,
  String path,
  List<String> errors,
) {
  if (value is! Map) {
    errors.add('$path: expected an object, got ${value.runtimeType}');
    return;
  }
  final props = (def['properties'] as Map?)?.cast<String, dynamic>() ?? {};
  for (final required in (def['required'] as List?) ?? const []) {
    if (!value.containsKey(required)) {
      errors.add('$path: missing required "$required"');
    }
  }
  if (def['additionalProperties'] == false) {
    for (final key in value.keys) {
      if (!props.containsKey(key)) errors.add('$path: unknown key "$key"');
    }
  }

  value.forEach((key, child) {
    final prop = props[key] as Map?;
    if (prop == null) return;
    _checkValue(
      schema,
      prop.cast<String, dynamic>(),
      child,
      '$path.$key',
      errors,
    );
  });
}

void _checkValue(
  Map<String, dynamic> schema,
  Map<String, dynamic> prop,
  Object? value,
  String path,
  List<String> errors,
) {
  final ref = prop[r'$ref'] as String?;
  if (ref != null) {
    final name = ref.split('/').last;
    if (name == 'finder') return;
    _check(schema, name, value, path, errors);
    return;
  }

  final options = prop['enum'] as List?;
  if (options != null && !options.contains(value)) {
    errors.add('$path: "$value" is not one of $options');
  }

  final type = prop['type'];
  if (type is List) {
    final allowed = type.map((e) => '$e').toSet();
    final kind = switch (value) {
      null => 'null',
      String() => 'string',
      int() => 'integer',
      num() => 'number',
      bool() => 'boolean',
      List() => 'array',
      Map() => 'object',
      _ => value.runtimeType.toString(),
    };
    final ok = allowed.contains(kind) ||
        (kind == 'integer' && allowed.contains('number'));
    if (!ok) {
      errors.add('$path: expected one of $allowed, got $kind');
    }
    if (value is List) {
      final items = (prop['items'] as Map?)?.cast<String, dynamic>();
      if (items != null) {
        for (final (index, item) in value.indexed) {
          _checkValue(schema, items, item, '$path[$index]', errors);
        }
      }
    }
    return;
  }

  switch (type as String?) {
    case 'string':
      if (value is! String) errors.add('$path: expected a string');
      final minLength = prop['minLength'];
      if (value is String && minLength is int && value.length < minLength) {
        errors.add('$path: string shorter than $minLength');
      }
      final pattern = prop['pattern'];
      if (value is String &&
          pattern is String &&
          !RegExp(pattern).hasMatch(value)) {
        errors.add('$path: does not match /$pattern/');
      }
    case 'boolean':
      if (value is! bool) errors.add('$path: expected a boolean');
    case 'integer':
      if (value is! int) errors.add('$path: expected an integer');
    case 'number':
      if (value is! num) errors.add('$path: expected a number');
    case 'object':
      if (value is! Map) {
        errors.add('$path: expected an object');
        return;
      }
      // Free objects (params, extract, …) — only recurse when properties
      // are spelled out and additionalProperties is false.
      if (prop['additionalProperties'] == false) {
        _checkObject(schema, prop, value, path, errors);
      }
    case 'array':
      if (value is! List) {
        errors.add('$path: expected an array');
        return;
      }
      final items = (prop['items'] as Map?)?.cast<String, dynamic>();
      if (items == null) return;
      for (final (index, item) in value.indexed) {
        _checkValue(schema, items, item, '$path[$index]', errors);
      }
  }
}

void _validateCatalog(
  Map<String, dynamic> schema,
  Object? decoded,
  String label,
  List<String> errors,
) {
  if (decoded is! Map<String, dynamic>) {
    errors.add('$label: not an object');
    return;
  }

  final top = (schema['properties'] as Map).cast<String, dynamic>();
  for (final required in (schema['required'] as List?) ?? const []) {
    if (!decoded.containsKey(required)) {
      errors.add('$label: missing required "$required"');
    }
  }
  if (schema['additionalProperties'] == false) {
    for (final key in decoded.keys) {
      if (!top.containsKey(key)) {
        errors.add('$label: unknown top-level key "$key"');
      }
    }
  }
  decoded.forEach((key, child) {
    final prop = top[key] as Map?;
    if (prop == null) return;
    _checkValue(
      schema,
      prop.cast<String, dynamic>(),
      child,
      '$label.$key',
      errors,
    );
  });
}

/// ```json … ``` blocks that look like flow catalogs.
List<({String label, String json})> _markdownCatalogs(
  String path,
  String source,
) {
  final out = <({String label, String json})>[];
  final blocks = RegExp(
    r'```json\n([\s\S]*?)```',
    multiLine: true,
  ).allMatches(source);
  var index = 0;
  for (final match in blocks) {
    final body = match.group(1)!.trim();
    if (!body.contains('"flows"')) continue;
    index += 1;
    out.add((label: '$path json#$index', json: body));
  }
  return out;
}

/// The hero `signInFlowJson` template literal on the Astro landing page.
({String label, String json}) _astroCatalog(String path, String source) {
  final match = RegExp(
    r"const signInFlowJson = `([\s\S]*?)`;",
  ).firstMatch(source);
  expect(
    match,
    isNotNull,
    reason: '$path must define const signInFlowJson = `…`; for the hero',
  );
  return (label: '$path signInFlowJson', json: match!.group(1)!.trim());
}

void main() {
  final schema = _schema();

  test('docs and landing flow examples match Flow Format 1.0', () {
    final sources = <({String label, String json})>[
      ..._markdownCatalogs(
        'README.md',
        File('README.md').readAsStringSync(),
      ),
      ..._markdownCatalogs(
        'doc/quickstart.md',
        File('doc/quickstart.md').readAsStringSync(),
      ),
      _astroCatalog(
        'website/src/pages/index.astro',
        File('website/src/pages/index.astro').readAsStringSync(),
      ),
    ];

    expect(
      sources,
      hasLength(greaterThanOrEqualTo(3)),
      reason: 'expected README, quickstart, and landing catalogs',
    );

    final errors = <String>[];
    for (final source in sources) {
      late final Object? decoded;
      try {
        decoded = jsonDecode(source.json);
      } on FormatException catch (e) {
        errors.add('${source.label}: invalid JSON ($e)');
        continue;
      }
      _validateCatalog(schema, decoded, source.label, errors);
    }

    expect(errors, isEmpty, reason: errors.join('\n'));
  });
}
