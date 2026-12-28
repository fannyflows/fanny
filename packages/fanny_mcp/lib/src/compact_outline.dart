const _fieldOrder = ['type', 'text', 'label', 'identifier', 'key'];
final _overflow = RegExp(r'^… [0-9]+ more$');

/// Projects Fanny outline rows into a stable, one-physical-line format.
String compactOutline(List<String> lines) {
  return lines.map(_compactRow).join('\n');
}

/// Whether [lines] include Fanny's truncation marker (`… N more`).
bool isTruncatedOutline(List<String> lines) => lines.any(_overflow.hasMatch);

/// Projects Fanny outline rows into objects with `type`, `text`, `label`,
/// `identifier` and `key`. A row that does not parse is kept whole under `row`.
List<Map<String, String>> outlineElements(List<String> lines) => [
  for (final line in lines)
    if (!_overflow.hasMatch(line))
      switch (_parseRow(line)) {
        final fields? => {
          for (final name in _fieldOrder)
            if (fields[name] case final value?) name: _unquote(value),
        },
        null => {'row': line},
      },
];

String _unquote(String value) {
  if (value.length < 2 || !value.startsWith('"') || !value.endsWith('"')) {
    return value;
  }
  return value
      .substring(1, value.length - 1)
      .replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1]!);
}

String _compactRow(String line) {
  if (_overflow.hasMatch(line)) return line;
  final fields = _parseRow(line);
  if (fields == null) return 'row=${_quote(line)}';
  return [
    for (final name in _fieldOrder)
      if (fields.containsKey(name)) '$name=${fields[name]}',
  ].join(' ');
}

Map<String, String>? _parseRow(String line) {
  if (line.contains('\r') || line.contains('\n')) return null;
  final fields = <String, String>{};
  var cursor = 0;
  while (cursor < line.length) {
    final nameStart = cursor;
    while (cursor < line.length && _isFieldChar(line.codeUnitAt(cursor))) {
      cursor++;
    }
    if (nameStart == cursor || cursor >= line.length || line[cursor] != '=') {
      return null;
    }
    final name = line.substring(nameStart, cursor);
    if (!_fieldOrder.contains(name) || fields.containsKey(name)) {
      return null;
    }
    cursor++;
    final valueStart = cursor;
    if (cursor < line.length && line[cursor] == '"') {
      cursor++;
      var escaped = false;
      var closed = false;
      while (cursor < line.length) {
        final char = line[cursor++];
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          closed = true;
          break;
        }
      }
      if (!closed || escaped) return null;
    } else {
      while (cursor < line.length && line[cursor] != ' ') {
        cursor++;
      }
    }
    final value = line.substring(valueStart, cursor);
    if (value.isEmpty || (cursor < line.length && line[cursor] != ' ')) {
      return null;
    }
    fields[name] = value;
    while (cursor < line.length && line[cursor] == ' ') {
      cursor++;
    }
  }

  return fields.isEmpty ? null : fields;
}

bool _isFieldChar(int char) =>
    (char >= 65 && char <= 90) || (char >= 97 && char <= 122);

String _quote(String value) =>
    '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\r', r'\r').replaceAll('\n', r'\n')}"';
