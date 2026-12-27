import 'dart:math';

/// Seeded values behind `$random.*`.
///
/// One instance belongs to one flow run. The same [seed] yields the same
/// sequence, and each resolution draws the next value. Zero dependencies:
/// the generator is `dart:math` [Random].
final class FlowRandom {
  FlowRandom(this.seed) : _random = Random(seed);

  /// The seed this generator was started with.
  final int seed;

  final Random _random;
  final List<String> _draws = [];

  /// Token names `$random.<name>` accepts, in documentation order.
  static const names = <String>[
    'uuid',
    'email',
    'int',
    'digits',
    'word',
    'name',
  ];

  /// Names drawn so far, in order. A rerun replays this list to continue
  /// the same sequence.
  List<String> get draws => List.unmodifiable(_draws);

  /// A seed for a run that did not name one.
  ///
  /// Fits in 31 bits so the value is the same shape on every platform
  /// `dart:math` supports.
  static int freshSeed() => Random().nextInt(0x7fffffff);

  /// Draws the value for `$random.[name]`, or null when [name] is unknown.
  Object? next(String name) {
    final value = switch (name) {
      'uuid' => _uuid(),
      'email' => _email(),
      'int' => _random.nextInt(1000000),
      'digits' => _digits(6),
      'word' => _words[_random.nextInt(_words.length)],
      'name' =>
        '${_firstNames[_random.nextInt(_firstNames.length)]} '
            '${_lastNames[_random.nextInt(_lastNames.length)]}',
      _ => null,
    };
    if (value != null) _draws.add(name);
    return value;
  }

  /// Redraws [names] so this generator sits where the recorded run left it.
  void replay(Iterable<String> names) {
    for (final name in names) {
      next(name);
    }
  }

  String _email() {
    final word = _words[_random.nextInt(_words.length)];
    return '$word${_digits(4)}@example.com';
  }

  String _digits(int length) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_random.nextInt(10));
    }
    return buffer.toString();
  }

  /// RFC 4122 version 4 layout, filled from this generator rather than
  /// `Random.secure`, so the seed still decides the value.
  String _uuid() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = [
      for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}

const _words = <String>[
  'amber',
  'cedar',
  'coral',
  'delta',
  'ember',
  'flint',
  'harbor',
  'ivory',
  'maple',
  'north',
  'olive',
  'pearl',
  'quartz',
  'ridge',
  'sable',
  'tide',
];

const _firstNames = <String>[
  'Ada',
  'Bruno',
  'Clara',
  'Diego',
  'Elena',
  'Farah',
  'Hugo',
  'Ines',
  'Jonas',
  'Leila',
  'Mateo',
  'Nora',
];

const _lastNames = <String>[
  'Alvarez',
  'Berg',
  'Costa',
  'Duarte',
  'Ellis',
  'Fischer',
  'Moreau',
  'Nakamura',
  'Okafor',
  'Petrov',
  'Singh',
  'Walsh',
];
